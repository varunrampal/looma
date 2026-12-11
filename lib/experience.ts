export const timeZones=['UTC','America/Vancouver','America/Edmonton','America/Regina','America/Winnipeg','America/Toronto','America/Halifax','America/St_Johns','America/Los_Angeles','America/Phoenix','America/Denver','America/Chicago','America/New_York','America/Anchorage','Pacific/Honolulu'] as const;
export const sorts=['newest','oldest','priority','followup'] as const;
export type Sort=typeof sorts[number];
export function sortValue(v:unknown):Sort{return sorts.find(x=>x===v)||'newest';}
export function timestampLabel(value:string,zone:string){return new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',timeZoneName:'short'}).format(new Date(value));}
export function consentLabel(value:boolean|null,kind:'contact'|'marketing'){return value===null?'Not recorded':value?'Granted':kind==='contact'?'Withdrawn':'Not granted / withdrawn';}
export function isUnread(lead:{captureFormId:string|null;reviewedAt:string|null;archivedAt:string|null}){return !!lead.captureFormId&&!lead.reviewedAt&&!lead.archivedAt;}
export function contactHref(kind:'email'|'phone',value:string){if(kind==='email')return /^[^\s@<>?,#]+@[^\s@<>?,#]+\.[^\s@<>?,#]+$/.test(value)?'mailto:'+encodeURIComponent(value).replace(/%40/g,'@'):null;const phone=value.replace(/[\s().-]/g,'');return /^\+?\d{7,15}$/.test(phone)?'tel:'+phone:null;}
