import type { FastifyInstance } from "fastify";
import {query} from "../src/db.js";
import assert from "node:assert/strict";
export async function issue(app:FastifyInstance,suffix:string,purpose="signup") {
  process.env.RESEND_API_KEY="mock";
  process.env.MAIL_FROM="test@example.com";
  const original=global.fetch;
  let code="";
  global.fetch=async (_,init)=>{
    code=JSON.parse(String(init?.body)).text.match(/[0-9]{6}/)[0];
    return new Response("{}");
  };
  try {
    const result=await app.inject({method:"POST",url:"/auth/"+purpose+"-request",payload:{email:suffix+"@example.com"}});
    assert.equal(result.statusCode,200,result.body);
    assert.ok(code);
    const invite=suffix.toUpperCase();
    await query("INSERT INTO artist_invites(code) VALUES ($1) ON CONFLICT DO NOTHING",[invite]);
    return {code,invite};
  } finally {global.fetch=original;}
}
