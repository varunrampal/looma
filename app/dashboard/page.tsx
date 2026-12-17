import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {businesses,leads,members,invitations,leadReviews} from '@/lib/schema';
import {and,asc,desc,eq,sql} from 'drizzle-orm';
import {redirect} from 'next/navigation';
import {stages,priorities,pageNumber,pageSize,escapeLike} from '@/lib/crm';
import CRM from './crm-client';
import {sortValue} from '@/lib/experience';
export const dynamic='force-dynamic';
export const metadata={title:'Company',robots:{index:false,follow:false}};
export default async function Dashboard({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const u=await identity();if(!u)redirect('/login');const p=await searchParams;const str=(k:string)=>typeof p[k]==='string'?p[k] as string:'';
 const sort=sortValue(str('sort'));
 const q=str('q').trim().slice(0,120), stage=stages.find(s=>s===str('stage'))||'', priority=priorities.find(s=>s===str('priority'))||'', archived=str('archived')==='1', view=['board','list'].includes(str('view'))?str('view'):'home', requested=pageNumber(str('page'));
 const data=await tenant(u.id,async tx=>{
 await tx.execute(sql`select set_config('looma.email',${u.email},true)`);
 const pendingInvites=await tx.select({id:invitations.id,role:invitations.role,businessName:sql<string>`looma.invited_business_name(${invitations.businessId})`}).from(invitations).where(sql`${invitations.email}=looma.actor_email() and ${invitations.acceptedAt} is null and ${invitations.revokedAt} is null and ${invitations.expiresAt}>now()`);
 const all=await tx.select({id:businesses.id,name:businesses.name,ownerId:businesses.ownerId,timezone:businesses.timezone}).from(businesses).orderBy(desc(businesses.createdAt),desc(businesses.id));
 const entitlement=(await tx.execute(sql`select looma.account_status() as value`)).rows[0]?.value as import('@/lib/entitlements').Entitlement;
 const selected=all.find(b=>b.id===str('business'))||(!str('business')?all[0]:undefined);
 if(!selected)return {entitlement,companyActive:false,all,selected:null,role:null,rows:[],team:[],invites:[],pendingInvites,total:0,page:1,kpis:{total:0,newCount:0,open:0,won:0,lost:0,due:0,cad:0,usd:0},counts:[]};
 const own=selected.ownerId===u.id;
 const team=own?await tx.select().from(members).where(eq(members.businessId,selected.id)):[];
 const invites=own?await tx.select().from(invitations).where(eq(invitations.businessId,selected.id)):[];
 const [membership]=own?[]:await tx.select().from(members).where(and(eq(members.businessId,selected.id),eq(members.userId,u.id)));
 const role=own?'owner':membership?.role||null;
 const base=and(eq(leads.businessId,selected.id),archived?sql`${leads.archivedAt} is not null`:sql`${leads.archivedAt} is null`);
 const filters=and(base,stage?eq(leads.stage,stage):undefined,priority?eq(leads.priority,priority):undefined,q?sql`(${leads.name} ilike ${'%'+escapeLike(q)+'%'} or ${leads.service} ilike ${'%'+escapeLike(q)+'%'} or ${leads.email} ilike ${'%'+escapeLike(q)+'%'} or ${leads.phone} ilike ${'%'+escapeLike(q)+'%'})`:undefined);
 const [count]=await tx.select({n:sql<number>`count(*)::int`}).from(leads).where(filters);const total=count?.n||0;const page=Math.min(requested,Math.max(1,Math.ceil(total/pageSize)));
 const ordering=sort==='oldest'?[asc(leads.createdAt),asc(leads.id)]:sort==='priority'?[sql`case ${leads.priority} when 'Urgent' then 0 when 'High' then 1 when 'Medium' then 2 else 3 end`,desc(leads.createdAt),desc(leads.id)]:sort==='followup'?[sql`${leads.followUp} asc nulls last`,desc(leads.createdAt),desc(leads.id)]:[desc(leads.createdAt),desc(leads.id)];
 const rows=await tx.select().from(leads).where(filters).orderBy(...ordering).limit(pageSize).offset((page-1)*pageSize);
 const reviews=rows.length?await tx.select({leadId:leadReviews.leadId,reviewedAt:leadReviews.reviewedAt}).from(leadReviews).where(sql`${leadReviews.leadId} in (${sql.join(rows.map(r=>sql`${r.id}::uuid`),sql`, `)})`):[];
 const counts=await tx.select({stage:leads.stage,n:sql<number>`count(*)::int`}).from(leads).where(filters).groupBy(leads.stage);
 const [kpis]=await tx.select({total:sql<number>`count(*)::int`,newCount:sql<number>`count(*) filter (where stage='New Lead')::int`,open:sql<number>`count(*) filter (where stage not in ('Won','Lost'))::int`,won:sql<number>`count(*) filter (where stage='Won')::int`,lost:sql<number>`count(*) filter (where stage='Lost')::int`,due:sql<number>`count(*) filter (where follow_up <= (now() at time zone ${selected.timezone})::date and stage not in ('Won','Lost'))::int`,cad:sql<number>`coalesce(sum(quote_cents) filter (where currency='CAD' and stage not in ('Won','Lost')),0)::float8`,usd:sql<number>`coalesce(sum(quote_cents) filter (where currency='USD' and stage not in ('Won','Lost')),0)::float8`}).from(leads).where(and(eq(leads.businessId,selected.id),sql`${leads.archivedAt} is null`));
 const companyActive=(await tx.execute(sql`select looma.company_access(${selected.id}::uuid) as value`)).rows[0]?.value===true;
 return {entitlement,companyActive,all,selected,role,rows:rows.map(r=>({...r,reviewedAt:reviews.find(v=>v.leadId===r.id)?.reviewedAt.toISOString()||null,createdAt:r.createdAt.toISOString(),updatedAt:r.updatedAt.toISOString(),archivedAt:r.archivedAt?.toISOString()||null})),team:team.map(m=>({...m,email:invites.find(i=>i.acceptedBy===m.userId)?.email||null})),invites:invites.filter(i=>!i.acceptedAt&&!i.revokedAt).map(i=>({id:i.id,email:i.email,role:i.role,expiresAt:i.expiresAt.toISOString()})),pendingInvites,total,page,kpis,counts};
 });
 return <CRM key={data.selected?.id||'empty'} data={data} user={{id:u.id,email:u.email}} filters={{q,stage,priority,archived,view,sort}} invalidWorkspace={!!str('business')&&!data.selected}/>;
}
