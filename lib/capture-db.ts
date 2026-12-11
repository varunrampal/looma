import 'server-only';
import {Pool} from 'pg';
import type {PublicForm,CapturePayload} from './capture-helpers';
let pool:Pool|undefined;
async function publicQuery<T>(text:string,values:unknown[]):Promise<T>{
 const connectionString=process.env.CAPTURE_DATABASE_URL;
 if(!connectionString)throw new Error('Capture database not configured');
 const u=new URL(connectionString);if(u.username!=='looma_capture'||u.searchParams.get('sslmode')!=='verify-full')throw new Error('Unsafe capture connection');
 pool??=new Pool({connectionString,max:2,connectionTimeoutMillis:10000,idleTimeoutMillis:10000});
 const c=await pool.connect();try{const check=await c.query("select current_user as role, (select rolsuper or rolbypassrls or rolcreaterole or rolcreatedb or rolinherit from pg_roles where rolname=current_user) as bypass");if(check.rows[0]?.role!=='looma_capture'||check.rows[0]?.bypass!==false)throw new Error('Unsafe capture role');const result=await c.query(text,values);return result.rows[0]?.value as T;}finally{c.release();}
}
export function publicForm(id:string){return publicQuery<PublicForm|null>('select looma.public_capture_form($1::uuid) as value',[id]);}
export type SubmissionResult={status:'created'|'duplicate'|'limited'|'invalid'|'unavailable';receiptId?:string;ownerEmail?:string|null;customerEmail?:string|null};
export function captureSubmit(id:string,revision:number,payload:CapturePayload,ip:string,fp:string,eh:string){return publicQuery<SubmissionResult>('select looma.submit_capture($1::uuid,$2::integer,$3::jsonb,$4,$5,$6) as value',[id,revision,JSON.stringify(payload),ip,fp,eh]);}
export async function captureMailResult(id:string,kind:'owner'|'customer',outcome:'sent'|'failed'|'skipped'){await publicQuery('select looma.capture_mail_result($1::uuid,$2,$3) as value',[id,kind,outcome]);}
