// Commercial catalogue. Not a payment or entitlement authority.
export const PLANS = [
 {id:'starter',name:'Starter',companies:2,monthly:39,annualMonthly:29,theme:'amber',tag:'Get organized',audience:'Small teams · Service businesses',description:'Organize enquiries, book visits and follow up with customers.'},
 {id:'professional',name:'Professional',companies:4,monthly:59,annualMonthly:49,theme:'green',tag:'Grow faster',audience:'Growing teams · Multiple companies',description:'Manage more companies from one account.'},
 {id:'premium',name:'Premium',companies:6,monthly:89,annualMonthly:69,theme:'indigo',tag:'Scale confidently',audience:'Multi-company operators',description:'Our largest company allowance for established operators.'}
] as const;
export type PlanId=typeof PLANS[number]['id'];
export function findPlan(value:unknown){return PLANS.find(p=>p.id===value);}
export function billingCycle(value:unknown):'monthly'|'annual'{return value==='annual'?'annual':'monthly';}
export function priceFor(monthly:number,annualMonthly:number,cycle:BillingCycle){
 const cents=monthly*100;const annual=cycle==='annual';const perMonth=annual?annualMonthly*100:cents;
 return {perMonth,total:perMonth*(annual?12:1),savings:annual?(cents-perMonth)*12:0};
}
export function usd(cents:number){return new Intl.NumberFormat('en-US',{style:'currency',currency:'USD',minimumFractionDigits:cents%100?2:0,maximumFractionDigits:2}).format(cents/100);}
export function planFits(used:number,limit:number){return used<=limit;}
export const CORE_FEATURES=['Lead management CRM','Visual sales pipeline','Hosted and embeddable enquiry forms','Appointment calendar and staff scheduling','Automated reminders and follow-ups','Editable email templates','Team invitations and consent management'] as const;
export const FUTURE_FEATURES=[['AI lead intelligence','Not planned','Planned','Planned'],['Advanced reporting','Not finalized','Planned','Planned'],['Enhanced branding','Not finalized','Planned','Planned'],['Cross-company reporting','Not planned','Not planned','Planned'],['White-label options','Not planned','Not planned','Proposed'],['Priority support','Not finalized','Not finalized','Proposed']] as const;

export type BillingCycle=ReturnType<typeof billingCycle>;
export function cataloguePrice(id:PlanId,cycle:BillingCycle){
 const plan=PLANS.find(p=>p.id===id)!;
 return priceFor(plan.monthly,plan.annualMonthly,cycle);
}
export function money(cents:number){return `${usd(cents)} USD`;}
export function suggestedPlan(required:number){return Number.isInteger(required)&&required>=1?PLANS.find(p=>p.companies>=required):undefined;}
export type FeatureRow={name:string;description:string;values:readonly [string,string,string]};
export type FeatureGroup={name:string;future?:boolean;rows:FeatureRow[]};
const included=(name:string,description:string):FeatureRow=>({name,description,values:['Included','Included','Included']});
export const FEATURE_GROUPS:FeatureGroup[]=[
 {name:'Company management',rows:[{name:'Company allowance',description:'Each company has independent customers, staff, forms and settings.',values:['2','4','6']},included('Company switching','Manage your owned companies from one login.'),included('Team permissions','Invite staff and control access separately for each company.')]},
 {name:'CRM & lead capture',rows:[included('Lead management CRM','Organize customer contact details, notes and follow-up dates.'),included('Visual sales pipeline','Track leads as they move from enquiry to won or lost.'),included('Website enquiry forms','Share a hosted form or embed it on your website.'),included('Consent management','Record and withdraw communication permissions.'),included('Form analytics','Track submissions to your enquiry forms.')]},
 {name:'Appointments & automation',rows:[included('Appointment calendar','View appointments by month, week or agenda.'),included('Staff scheduling','Assign appointments and prevent overlapping bookings.'),included('Automated follow-ups','Schedule eligible emails when automation and delivery are configured.'),included('Editable email templates','Personalize reminder and follow-up messages.')]},
 {name:'Planned differences (not included today)',future:true,rows:FUTURE_FEATURES.map(([name,...values])=>({name,description:'Provisional roadmap item; not currently included or purchasable.',values}))}
];
export function comparisonGroups(onlyDifferences:boolean){return FEATURE_GROUPS.map(g=>({...g,rows:g.rows.filter(r=>!onlyDifferences||new Set(r.values).size>1)})).filter(g=>g.rows.length>0);}
