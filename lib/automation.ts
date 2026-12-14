export const kinds=['untouched','due_followup','reminder','after_visit','quote_followup'] as const;
export type Kind=typeof kinds[number];
export const ruleInfo:Record<Kind,{label:string;description:string;subject:string;body:string}>= {
 untouched:{label:'New lead reminder',description:'Notify me after 24 hours if a lead is still new.',subject:'New enquiry needs attention',body:'Please review the new enquiry in Looma.'},
 due_followup:{label:'Follow-up reminder',description:'Notify me at 9 AM on a lead’s follow-up date.',subject:'Follow-up due',body:'A lead follow-up is due. Open Looma to review it.'},
 reminder:{label:'Appointment reminder',description:'Email the customer 24 hours before a visit (or immediately for shorter notice).',subject:'Appointment reminder',body:'Hello {{name}}, your appointment with {{business}} is scheduled for {{appointment}}.'},
 after_visit:{label:'After-visit follow-up',description:'Email the customer 24 hours after completion.',subject:'Following up on your appointment',body:'Hello {{name}}, thank you for meeting with {{business}}. Please contact us with any questions.'},
 quote_followup:{label:'Quote follow-up',description:'Email the customer 3 days after a quote enters Quote Sent.',subject:'Following up on your quote',body:'Hello {{name}}, do you have any questions about your quote from {{business}}?'}
};
export function localStamp(value:Date|string,zone:string){const p=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(new Date(value));const get=(k:string)=>p.find(x=>x.type===k)?.value;return `${get('year')}-${get('month')}-${get('day')}T${get('hour')}:${get('minute')}`;}
// Reject nonexistent and ambiguous wall times rather than silently shifting a booking at DST boundaries.
export function localInstant(value:string,zone:string):string|null{if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value))return null;const base=Date.parse(value+'Z');if(!Number.isFinite(base)||new Date(base).toISOString().slice(0,16)!==value)return null;const candidates=new Set<number>();for(const delta of [-86400000,0,86400000]){const sample=base+delta;const offset=Date.parse(localStamp(new Date(sample),zone)+'Z')-sample;const instant=base-offset;if(localStamp(new Date(instant),zone)===value)candidates.add(instant);}return candidates.size===1?new Date([...candidates][0]).toISOString():null;}
export function dayShift(day:string,n:number){const d=new Date(day+'T12:00:00Z');d.setUTCDate(d.getUTCDate()+n);return d.toISOString().slice(0,10);}
export function validDay(v:string){return /^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+'T00:00Z'))&&new Date(v+'T00:00Z').toISOString().slice(0,10)===v;}
export function calendarRange(day:string,view:string){const month=day.slice(0,7)+'-01';const dow=(d:string)=>(new Date(d+'T12:00Z').getUTCDay()+6)%7;const start=view==='month'?dayShift(month,-dow(month)):view==='week'?dayShift(day,-dow(day)):day;const end=dayShift(start,view==='month'?42:view==='week'?7:30);return {start,end};}
export function retryable(status:number){return status===408||status===409||status===429||status>=500;}
