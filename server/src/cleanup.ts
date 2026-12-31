export async function deleteTrackRecords(client: import("pg").PoolClient, trackIDs: string[]) {
  const ids = [...new Set(trackIDs)];
  if (!ids.length) return;

  await client.query("DELETE FROM heard_tracks WHERE track_id = ANY($1::text[])", [ids]);
  await client.query("DELETE FROM crate_events WHERE track_id = ANY($1::text[])", [ids]);
  await detachTracks(client,ids);
  await client.query("DELETE FROM tracks WHERE id = ANY($1::text[])", [ids]);
}

export async function detachTracks(client: import("pg").PoolClient, ids:string[]) {
  await client.query(
    `WITH cleaned AS (
       SELECT crate.user_id, crate.day,
              ARRAY(
                SELECT item.track_id
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE NOT (item.track_id = ANY($1::text[]))
                ORDER BY item.position
              ) AS track_ids,
              GREATEST(0, crate.current_index - (
                SELECT count(*)::integer
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE item.track_id = ANY($1::text[])
                  AND item.position <= crate.current_index
              )) AS current_index
       FROM daily_crates AS crate
       WHERE crate.track_ids && $1::text[]
     )
     UPDATE daily_crates AS crate
     SET track_ids = cleaned.track_ids,
         current_index = LEAST(cleaned.current_index, cardinality(cleaned.track_ids))
     FROM cleaned
     WHERE crate.user_id = cleaned.user_id AND crate.day = cleaned.day`,
    [ids],
  );
  await client.query(
    `WITH cleaned AS (
       SELECT crate.id,
              ARRAY(
                SELECT item.track_id
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE NOT (item.track_id = ANY($1::text[]))
                ORDER BY item.position
              ) AS track_ids,
              GREATEST(0, crate.current_index - (
                SELECT count(*)::integer
                FROM unnest(crate.track_ids) WITH ORDINALITY AS item(track_id, position)
                WHERE item.track_id = ANY($1::text[])
                  AND item.position <= crate.current_index
              )) AS current_index
       FROM extra_batches AS crate
       WHERE crate.track_ids && $1::text[]
     )
     UPDATE extra_batches AS crate
     SET track_ids = cleaned.track_ids,
         current_index = LEAST(cleaned.current_index, cardinality(cleaned.track_ids))
     FROM cleaned
     WHERE crate.id = cleaned.id`,
    [ids],
  );
  await client.query(
    `UPDATE crate_history AS history
     SET track_ids = ARRAY(
       SELECT item.track_id
       FROM unnest(history.track_ids) WITH ORDINALITY AS item(track_id, position)
       WHERE NOT (item.track_id = ANY($1::text[]))
       ORDER BY item.position
     )
     WHERE history.track_ids && $1::text[]`,
    [ids],
  );
}

export async function deleteUnreferencedMedia(client: import("pg").PoolClient, mediaKeys: Array<string | null>) {
  const keys = [...new Set(mediaKeys.filter((key): key is string => Boolean(key)))];
  if (!keys.length) return;
  await client.query(
    `DELETE FROM media_objects AS media
     WHERE media.key = ANY($1::text[])
       AND NOT EXISTS (SELECT 1 FROM tracks WHERE clip_key = media.key OR cover_key = media.key)
       AND NOT EXISTS (
         SELECT 1 FROM submissions
         WHERE clip_key = media.key OR cover_key = media.key OR profile_photo_key = media.key
       )
       AND NOT EXISTS (SELECT 1 FROM artists WHERE artwork_key = media.key OR background_key = media.key)
       AND NOT EXISTS (SELECT 1 FROM profiles WHERE photo_key = media.key)`,
    [keys],
  );
}
