import {redirect} from 'next/navigation';
import {sql} from 'drizzle-orm';
import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import type {Entitlement} from '@/lib/entitlements';
import {billingCycle,findPlan} from '@/lib/subscription';
import PricingExperience from '@/components/pricing-experience';
export const dynamic='force-dynamic';
export const metadata={title:'Subscription plans',robots:{index:false,follow:false}};
export default async function Subscription({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const u=await identity();if(!u)redirect('/login');
 const ent=await tenant(u.id,async tx=>(await tx.execute(sql`select looma.account_status() as value`)).rows[0]?.value as Entitlement|undefined);
 if(!ent)throw new Error('Account status unavailable');
 const p=await searchParams;
 return <PricingExperience account={ent} initialCycle={p.billing===undefined?'annual':billingCycle(p.billing)} initialPlan={findPlan(p.plan)?.id}/>;
}
