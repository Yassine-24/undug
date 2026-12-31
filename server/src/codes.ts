import crypto from "node:crypto";
import {pool,query} from "./db.js";
import type {FastifyInstance} from "fastify";
import type {PoolClient} from "pg";

function digest(value:string) {
  const key = process.env.JWT_SECRET;
  if (!key) throw new Error("JWT_SECRET required");
  return crypto.createHmac("sha256", key).update(value).digest("hex");
}

export function registerCodes(app:FastifyInstance) {
  for (const purpose of ["signup","reset"]) {
    app.post("/auth/"+purpose+"-request", async (request, reply) => {
      const {email:raw} = request.body as {email?:string};
      const email = raw?.trim().toLowerCase() ?? "";
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length>254)
        return reply.code(400).send({error:"Enter a valid email."});
      const key = process.env.RESEND_API_KEY, from = process.env.MAIL_FROM;
      if (!key || !from) return reply.code(503).send({error:"Email delivery is unavailable."});
      const code = crypto.randomInt(100000,1000000).toString();
      const hash = digest([purpose,email,code].join("|"));
      const source = digest(request.ip);
      await query("DELETE FROM email_codes WHERE sent_at < now()-interval '10 minutes'");
      const sent = await query(`INSERT INTO email_codes(email,purpose,digest,source)
        SELECT $1,$2,$3,$4 WHERE (SELECT count(*) FROM email_codes WHERE source=$4) < 30
        ON CONFLICT(email,purpose) DO UPDATE SET digest=$3,source=$4,sent_at=now(),attempts=0
        WHERE email_codes.sent_at < now()-interval '60 seconds' RETURNING email`, [email,purpose,hash,source]);
      if (!sent.rowCount) return reply.code(429).send({error:"Please wait before requesting another code."});
      try {
        const response = await fetch("https://api.resend.com/emails", {
          method:"POST", headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},
          body:JSON.stringify({from,to:[email],subject:"undug "+purpose+" code",text:"Your undug "+purpose+" code is "+code+". It expires in 10 minutes."}),
          signal:AbortSignal.timeout(10000)
        });
        if (!response.ok) throw new Error();
      } catch {
        await query("DELETE FROM email_codes WHERE email=$1 AND purpose=$2 AND digest=$3",[email,purpose,hash]);
        return reply.code(503).send({error:"Unable to send code. Please retry."});
      }
      return {ok:true};
    });
  }
}

// Failed attempts commit independently. A valid code is consumed only if the account change commits.
export async function withCode(email:string,purpose:string,code:string,perform:(client:PoolClient)=>Promise<void>) {
  if (!/^\d{6}$/.test(code)) return false;
  const client=await pool.connect();
  try {
    await client.query("BEGIN");
    const result=await client.query(`UPDATE email_codes SET attempts=attempts+1 WHERE email=$1 AND purpose=$2
      AND attempts<5 AND sent_at>now()-interval '10 minutes' RETURNING digest`,[email,purpose]);
    const valid=result.rows[0]?.digest===digest([purpose,email,code].join("|"));
    if(valid) {
      await perform(client);
      await client.query("DELETE FROM email_codes WHERE email=$1 AND purpose=$2",[email,purpose]);
    }
    await client.query("COMMIT");
    return valid;
  } catch(error) {
    await client.query("ROLLBACK");
    throw error;
  } finally { client.release(); }
}
