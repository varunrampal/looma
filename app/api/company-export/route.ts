import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {sql} from 'drizzle-orm';
import {validId} from '@/lib/capture-helpers';
export const dynamic='force-dynamic';
export async function GET(req:Request){
 const u=await identity();if(!u)return new Response('Sign in required',{status:401});
 const bid=new URL(req.url).searchParams.get('business')||'';if(!validId(bid))return new Response('Invalid company',{status:400});
 const data=await tenant(u.id,async tx=>{
  const b=(await tx.execute(sql`select id,name,timezone from looma.businesses where id=${bid}::uuid and owner_id=${u.id}`)).rows[0];if(!b)return null;
  const leads=(await tx.execute(sql`select * from looma.leads where business_id=${bid}::uuid`)).rows;
  const appointments=(await tx.execute(sql`select * from looma.appointments where business_id=${bid}::uuid`)).rows;
  return {company:b,leads,appointments};
 });if(!data)return new Response('Company unavailable',{status:404});
 return new Response(JSON.stringify(data,null,2),{headers:{'Content-Type':'application/json','Content-Disposition':'attachment; filename="looma-company-records.json"','Cache-Control':'private, no-store'}});
}
