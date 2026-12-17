import Link from 'next/link';
import {redirect,notFound} from 'next/navigation';
import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {businesses} from '@/lib/schema';
import {eq,sql} from 'drizzle-orm';
import {validId} from '@/lib/capture-helpers';
import FormBuilder,{type FormRow,type ReceiptRow,type StatRow,type DayRow} from './form-builder';
export const dynamic='force-dynamic';
export const metadata={title:'Lead capture forms',robots:{index:false,follow:false}};
export default async function Forms({searchParams}:{searchParams:Promise<{business?:string;form?:string}>}){
 const u=await identity();if(!u)redirect('/login');const {business,form}=await searchParams;if(typeof business!=='string'||!validId(business))notFound();
 const data=await tenant(u.id,async tx=>{
  const [b]=await tx.select().from(businesses).where(eq(businesses.id,business));if(!b||b.ownerId!==u.id)return null;
  const r=await tx.execute(sql`select id,title,description,color,services,ask_phone,ask_postal,ask_timing,ask_details,marketing_opt_in,privacy_url,privacy_contact,published,notify_owner,acknowledge,notify_email,revision,duplicates,color_override from looma.capture_forms where business_id=${business}::uuid order by created_at desc`);
  const br=await tx.execute(sql`select brand_color from looma.business_branding where business_id=${business}::uuid`);const companyBrandColor=String((br.rows[0] as {brand_color?:string}|undefined)?.brand_color||'#166b57');
  const forms=r.rows as unknown as FormRow[];const selected=forms.find(f=>f.id===form)||null;
  const stats=await tx.execute(sql`select r.form_id,count(*)::int as total,count(*) filter(where r.created_at>now()-interval '30 days')::int as recent,count(*) filter(where r.owner_mail='failed' or r.customer_mail='failed')::int as failures,count(*) filter(where l.stage='Won')::int as won,count(*) filter(where l.stage='Lost')::int as lost from looma.capture_receipts r join looma.leads l on l.id=r.lead_id and l.business_id=r.business_id where r.business_id=${business}::uuid group by r.form_id`);
  const sources=selected?await tx.execute(sql`select source,count(*)::int as total from looma.capture_receipts where business_id=${business}::uuid and form_id=${selected.id}::uuid group by source order by total desc limit 20`):{rows:[]};
  const days=selected?await tx.execute(sql`select (created_at at time zone 'UTC')::date::text as day,count(*)::int as total from looma.capture_receipts where business_id=${business}::uuid and form_id=${selected.id}::uuid and created_at>now()-interval '30 days' group by day order by day desc`):{rows:[]};
  const receipts=selected?await tx.execute(sql`select lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,privacy_notice,source,campaign,created_at::text as created_at,owner_mail,customer_mail from looma.capture_receipts where business_id=${business}::uuid and form_id=${selected.id}::uuid order by created_at desc limit 20`):{rows:[]};
  return {b,companyBrandColor,forms,selected,stats:stats.rows as unknown as StatRow[],sources:sources.rows as unknown as {source:string;total:number}[],days:days.rows as unknown as DayRow[],receipts:receipts.rows as unknown as ReceiptRow[]};
 });if(!data)notFound();
 const origin=new URL(process.env.SITE_URL||'http://localhost:3000').origin;
 return <main className="capture-admin"><header className="crm-header"><div><Link className="brand" href="/">◈ looma<span>.</span></Link><p className="eyebrow">COMPANY / LEAD CAPTURE</p><h1>{data.b.name}</h1><p className="muted">Create and publish enquiry forms.</p></div><Link className="button ghost" href={'/dashboard?business='+business}>Back to CRM</Link></header><FormBuilder key={(data.selected?.id||'new')+':'+(data.selected?.revision||0)} businessName={data.b.name} businessId={business} origin={origin} ownerEmail={u.email} {...data}/></main>;
}
