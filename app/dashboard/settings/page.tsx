import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {businesses,members,invitations} from '@/lib/schema';
import {and,desc,eq,sql} from 'drizzle-orm';
import {redirect,notFound} from 'next/navigation';
import FormBuilder,{type FormRow,type ReceiptRow,type StatRow,type DayRow} from '../forms/form-builder';
import CRM from '../crm-client';
import BrandingSettings from '../branding-settings';
import {validId} from '@/lib/capture-helpers';
export const dynamic='force-dynamic';
export const metadata={title:'Settings',robots:{index:false,follow:false}};
export default async function Settings({searchParams}:{searchParams:Promise<{business?:string;form?:string;tab?:string}>}){
 const u=await identity();if(!u)redirect('/login');const {business,form,tab}=await searchParams;
 const data=await tenant(u.id,async tx=>{
  await tx.execute(sql`select set_config('looma.email',${u.email},true)`);
  const all=await tx.select({id:businesses.id,name:businesses.name,ownerId:businesses.ownerId,timezone:businesses.timezone}).from(businesses).orderBy(desc(businesses.createdAt));
  const b=all.find(x=>x.id===business)||(!business?all[0]:null);if(!b||b.ownerId!==u.id)return null;
  const ent=(await tx.execute(sql`select looma.account_status() as value`)).rows[0]?.value as import('@/lib/entitlements').Entitlement;
  const teamRows=await tx.select().from(members).where(eq(members.businessId,b.id));const inviteRows=await tx.select().from(invitations).where(eq(invitations.businessId,b.id));const team=teamRows.map(m=>({...m,email:inviteRows.find(i=>i.acceptedBy===m.userId)?.email||null}));const invites=inviteRows.filter(i=>!i.acceptedAt&&!i.revokedAt).map(i=>({id:i.id,email:i.email,role:i.role,expiresAt:i.expiresAt.toISOString()}));
  const br=await tx.execute(sql`select display_name,logo_data,brand_color,theme from looma.business_branding where business_id=${b.id}::uuid`);const branding=(br.rows[0]||{display_name:'',logo_data:'',brand_color:'#166b57',theme:'clean'}) as {display_name:string;logo_data:string;brand_color:string;theme:'clean'|'soft'|'bold'};
  const r=await tx.execute(sql`select id,title,description,color,services,ask_phone,ask_postal,ask_timing,ask_details,marketing_opt_in,privacy_url,privacy_contact,published,notify_owner,acknowledge,notify_email,revision,duplicates,color_override from looma.capture_forms where business_id=${b.id}::uuid order by created_at desc`);
  const forms=r.rows as unknown as FormRow[];const selected=forms.find(f=>f.id===form)||null;
  const stats=await tx.execute(sql`select r.form_id,count(*)::int as total,count(*) filter(where r.created_at>now()-interval '30 days')::int as recent,count(*) filter(where r.owner_mail='failed' or r.customer_mail='failed')::int as failures,count(*) filter(where l.stage='Won')::int as won,count(*) filter(where l.stage='Lost')::int as lost from looma.capture_receipts r join looma.leads l on l.id=r.lead_id and l.business_id=r.business_id where r.business_id=${b.id}::uuid group by r.form_id`);
  const sources=selected?await tx.execute(sql`select source,count(*)::int as total from looma.capture_receipts where business_id=${b.id}::uuid and form_id=${selected.id}::uuid group by source order by total desc limit 20`):{rows:[]};
  const days=selected?await tx.execute(sql`select (created_at at time zone 'UTC')::date::text as day,count(*)::int as total from looma.capture_receipts where business_id=${b.id}::uuid and form_id=${selected.id}::uuid and created_at>now()-interval '30 days' group by day order by day desc`):{rows:[]};
  const receipts=selected?await tx.execute(sql`select lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,privacy_notice,source,campaign,created_at::text as created_at,owner_mail,customer_mail from looma.capture_receipts where business_id=${b.id}::uuid and form_id=${selected.id}::uuid order by created_at desc limit 20`):{rows:[]};
  return {all,b,ent,branding,team,invites,forms,selected,stats:stats.rows as unknown as StatRow[],sources:sources.rows as unknown as {source:string;total:number}[],days:days.rows as unknown as DayRow[],receipts:receipts.rows as unknown as ReceiptRow[]};
 });if(!data){if(business&&!validId(business))notFound();notFound();}
 const origin=new URL(process.env.SITE_URL||'http://localhost:3000').origin;
 const formContent=<FormBuilder key={(data.selected?.id||'new')+':'+(data.selected?.revision||0)} businessName={data.b.name} businessId={data.b.id} origin={origin} ownerEmail={u.email} companyBrandColor={data.branding.brand_color} forms={data.forms} selected={data.selected} stats={data.stats} sources={data.sources} days={data.days} receipts={data.receipts}/>;
 const brandingContent=<BrandingSettings businessId={data.b.id} businessName={data.b.name} displayName={data.branding.display_name} logo={data.branding.logo_data} brandColor={data.branding.brand_color} theme={data.branding.theme}/>;
 const stub={entitlement:data.ent,companyActive:true,all:data.all,selected:data.b,role:'owner',rows:[],team:data.team,invites:data.invites,pendingInvites:[],total:0,page:1,kpis:{total:0,newCount:0,open:0,won:0,lost:0,due:0,cad:0,usd:0},counts:[]} as any;
 return <CRM data={stub} user={{id:u.id,email:u.email}} filters={{q:'',stage:'',priority:'',archived:false,view:'list',sort:'newest'}} invalidWorkspace={false} settings={{forms:formContent,branding:brandingContent,businessId:data.b.id,activeTab:tab==='timezone'?'Time zone':tab==='branding'?'Branding':tab==='forms'?'Lead capture forms':tab==='companies'?'Companies':tab==='team'?'Team access':tab==='subscription'?'Manage subscription':'All Settings'}}/>;
}
