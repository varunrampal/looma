import type {MetadataRoute} from 'next';
export default function robots():MetadataRoute.Robots{return {rules:{userAgent:'*',allow:'/',disallow:['/dashboard','/login','/api/','/f/']},...(process.env.SITE_URL?.startsWith('https://')?{sitemap:process.env.SITE_URL+'/sitemap.xml'}:{})}}
