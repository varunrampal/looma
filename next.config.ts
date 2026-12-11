import type {NextConfig} from 'next';
const config:NextConfig={async headers(){return [{source:'/f/:path*',headers:[{key:'Cache-Control',value:'private, no-store'},{key:'X-Robots-Tag',value:'noindex, nofollow'},{key:'Referrer-Policy',value:'no-referrer'}]},{source:'/dashboard/:path*',headers:[{key:'Cache-Control',value:'private, no-store'},{key:'X-Robots-Tag',value:'noindex, nofollow'},{key:'X-Frame-Options',value:'DENY'}]},{source:'/login',headers:[{key:'X-Frame-Options',value:'DENY'}]}]}};
export default config;
