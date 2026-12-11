import 'server-only';
import {createHmac} from 'node:crypto';
import {isIP} from 'node:net';
import {turnstileResultOK} from './capture-helpers';
export function captureConfig(){
 const origin=new URL(process.env.SITE_URL||'http://localhost:3000');
 const local=origin.hostname==='localhost'||origin.hostname==='127.0.0.1';
 const testing=process.env.CAPTURE_TEST_MODE==='true'&&process.env.NODE_ENV==='development'&&local&&!process.env.VERCEL;
 if(!local&&origin.protocol!=='https:')throw new Error('HTTPS required');
 const sitekey=process.env.TURNSTILE_SITE_KEY||'',secret=process.env.TURNSTILE_SECRET_KEY||'',hashKey=process.env.CAPTURE_HASH_SECRET||'';
 if(!sitekey||!secret||! /^[a-fA-F0-9]{64}$/.test(hashKey))throw new Error('Capture configuration incomplete');
 if(!testing&&(/^[123]x0{10}/.test(sitekey)||/^[123]x0{10}/.test(secret)||process.env.CAPTURE_TEST_MODE==='true'))throw new Error('Test Turnstile credentials prohibited');
 return {origin,testing,sitekey,secret,hashKey};
}
export function hashCapture(key:string,domain:string,value:string){return createHmac('sha256',key).update(domain+'\0'+value).digest('hex');}
export function visitorIP(request:Request,testing:boolean){if(process.env.VERCEL==='1'){const ip=request.headers.get('x-vercel-forwarded-for')?.trim()||'';if(!isIP(ip))throw new Error('Missing trusted client IP');return ip;}if(testing||process.env.NODE_ENV==='development')return '127.0.0.1';throw new Error('Trusted proxy not configured');}
export async function verifyChallenge(token:string,ip:string,cfg:ReturnType<typeof captureConfig>){
 const body=new URLSearchParams({secret:cfg.secret,response:token,remoteip:ip});
 const response=await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify',{method:'POST',body,cache:'no-store',signal:AbortSignal.timeout(8000)});
 return response.ok&&turnstileResultOK(await response.json(),cfg.origin.hostname,cfg.testing);
}
export async function boundedJSON(request:Request,limit=16384):Promise<unknown>{
 if(!request.headers.get('content-type')?.toLowerCase().startsWith('application/json'))throw new Error('Invalid body');
 if(Number(request.headers.get('content-length')||0)>limit||!request.body)throw new Error('Invalid body');
 const r=request.body.getReader();const decoder=new TextDecoder('utf-8',{fatal:true});let size=0,text='';try{while(true){const {done,value}=await r.read();if(done)break;size+=value.byteLength;if(size>limit){await r.cancel();throw new Error('Too large');}text+=decoder.decode(value,{stream:true});}text+=decoder.decode();return JSON.parse(text);}finally{r.releaseLock();}
}
