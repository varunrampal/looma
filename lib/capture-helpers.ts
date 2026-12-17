export const CONTACT_TEXT='I agree to be contacted about this enquiry.';
export const MARKETING_TEXT='I agree to receive optional marketing messages.';
export type PublicForm={id:string;businessName:string;logo:string;theme:'clean'|'soft'|'bold';title:string;description:string;color:string;services:string[];askPhone:boolean;askPostal:boolean;askTiming:boolean;askDetails:boolean;marketingOptIn:boolean;privacyUrl:string;privacyNotice?:string|null;revision:number};
export type CapturePayload={name:string;email:string;service:string;phone:string;postal:string;timing:string;details:string;source:string;campaign:string;contactConsent:boolean;marketingConsent:boolean};
export const validId=(v:string)=>/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
function field(o:Record<string,unknown>,key:string,max:number,required=false){const v=o[key]??'';if(typeof v!=='string'||v.length>max||required&&!v.trim()||v.includes('\0'))throw new Error('Invalid '+key);return v.trim();}
export function validateCapture(input:unknown,f:PublicForm):{payload:CapturePayload;token:string}{
 if(!input||typeof input!=='object'||Array.isArray(input))throw new Error('Invalid enquiry');const o=input as Record<string,unknown>;
 if(o.revision!==f.revision||o.contactConsent!==true||o.website)throw new Error('Invalid enquiry');
 const email=field(o,'email',254,true).toLowerCase(),service=field(o,'service',120,true);
 if(!/^[^\s@,<>]+@[^\s@,<>]+\.[^\s@,<>]+$/.test(email)||!f.services.includes(service))throw new Error('Invalid email or service');
 const payload={name:field(o,'name',120,true),email,service,phone:f.askPhone?field(o,'phone',50):'',postal:f.askPostal?field(o,'postal',20):'',timing:f.askTiming?field(o,'timing',120):'',details:f.askDetails?field(o,'details',3000):'',source:field(o,'source',160)||'Hosted form',campaign:field(o,'campaign',120),contactConsent:true,marketingConsent:f.marketingOptIn&&o.marketingConsent===true};
 return {payload,token:field(o,'token',2048,true)};
}
export function fingerprintPayload(p:CapturePayload){return JSON.stringify([p.name.toLowerCase(),p.email,p.service,p.phone.replace(/\s/g,''),p.postal.toUpperCase(),p.timing,p.details,p.contactConsent,p.marketingConsent]);}
export function validPrivacyUrl(v:string){if(!v)return true;try{const u=new URL(v);return u.protocol==='https:'&&!u.username&&!u.password&&!!u.hostname;}catch{return false;}}
export function formServices(v:string){const a=[...new Set(v.split(/\r?\n/).map(s=>s.trim()).filter(Boolean))];if(!a.length||a.length>20||a.some(s=>s.length>120||s.includes('\0')))throw new Error('Enter 1–20 services, one per line (120 characters max).');return a;}
export function turnstileResultOK(value:unknown,hostname:string,testing:boolean){if(!value||typeof value!=='object')return false;const v=value as Record<string,unknown>;return v.success===true&&(testing||(v.hostname===hostname&&v.action==='looma_capture'));}
