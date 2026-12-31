import {pool,query} from "./db.js";
import {references} from "./references.js";

// Conservative inventory check for one listener per genre. Excludes demos and missing Postgres bytes.
try {
  const result=await query<{id:string;artist_id:string;primary_genre:string;secondary_genre:string}>(
    `SELECT t.id,t.artist_id,t.primary_genre,t.secondary_genre FROM tracks t
       JOIN artists a ON a.id=t.artist_id JOIN media_objects m ON m.key=t.clip_key
       JOIN submissions s ON s.id::text=t.id AND s.rights_attested AND s.status='approved'
       WHERE t.status='approved' AND NOT (t.demo OR a.demo OR m.demo)
         AND octet_length(m.bytes)>0 AND $1=ANY(t.territories) ORDER BY t.id`,[process.env.PILOT_MARKET ?? "US"]);
  const groups=[...new Set(Object.values(references).flat())];
  console.table(groups.map(genre=>{
    const supply=new Map<string,number>();
    for(const track of result.rows) {
      if (![track.primary_genre,track.secondary_genre].includes(genre)) continue;
      supply.set(track.artist_id,1+(supply.get(track.artist_id)??0));
    }
    function simulate(size:number) {
      const inventory=[...supply.values()];
      for(let day=0;day<7;day++) {
        inventory.sort((a,b)=>b-a);
        if((inventory[size-1]??0)<1) return day;
        for(let index=0;index<size;index++) inventory[index]--;
      }
      return 7;
    }
    return {genre,artists:supply.size,clips:[...supply.values()].reduce((a,b)=>a+b,0),baseDays:simulate(8),withBonusDays:simulate(12)};
  }));
  console.table((await query("SELECT count(*) AS objects,coalesce(sum(octet_length(bytes)),0) AS bytes FROM media_objects")).rows);
} finally {await pool.end();}
