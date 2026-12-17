export const COMPANY_LIMITS={trial:1,starter:2,professional:4,premium:6,legacy:0} as const;
export type Entitlement={plan:keyof typeof COMPANY_LIMITS;endsAt:string|null;active:boolean;limit:number;used:number};
