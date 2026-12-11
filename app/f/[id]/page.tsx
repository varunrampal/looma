import {notFound} from 'next/navigation';
import {publicForm} from '@/lib/capture-db';
import {captureConfig} from '@/lib/capture-security';
import {validId} from '@/lib/capture-helpers';
import PublicCapture from './public-capture';
export const dynamic='force-dynamic';
export const metadata={title:'Request an enquiry',robots:{index:false,follow:false}};
export default async function Page({params,searchParams}:{params:Promise<{id:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const {id}=await params;if(!validId(id))notFound();
 const form=await publicForm(id);if(!form)notFound();const cfg=captureConfig();const p=await searchParams;
 const text=(k:string,n:number)=>typeof p[k]==='string'?p[k].slice(0,n):'';
 return <PublicCapture form={form} sitekey={cfg.sitekey} source={text('utm_source',160)|| (p.embed==='1'?'Website embed':'Hosted form')} campaign={text('utm_campaign',120)} embedded={p.embed==='1'}/>;
}
