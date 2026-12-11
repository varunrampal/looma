import 'server-only';
import {Pool} from 'pg';
import {drizzle, type NodePgDatabase} from 'drizzle-orm/node-postgres';
import {sql} from 'drizzle-orm';
let pool:Pool|undefined;
export async function tenant<T>(actor:string, fn:(tx:Parameters<Parameters<NodePgDatabase['transaction']>[0]>[0])=>Promise<T>):Promise<T>{
 if(!actor)throw new Error('Unauthenticated');
 const connectionString=process.env.DATABASE_URL;
 if(!connectionString||new URL(connectionString).searchParams.get('sslmode')!=='verify-full')throw new Error('DATABASE_URL must use sslmode=verify-full');
 pool??=new Pool({connectionString,max:3,connectionTimeoutMillis:10000,idleTimeoutMillis:10000});
 const db=drizzle(pool);
 return db.transaction(async tx=>{
 const check=await tx.execute(sql`select current_user as role, (select rolsuper or rolbypassrls or rolcreaterole or rolcreatedb or rolinherit from pg_roles where rolname=current_user) as bypass`);
 if(check.rows[0]?.role!=='looma_runtime'||check.rows[0]?.bypass!==false)throw new Error('Unsafe database role');
 await tx.execute(sql`select set_config('looma.actor',${actor},true)`);
 return fn(tx);
 });
}
