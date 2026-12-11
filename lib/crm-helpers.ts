export function quoteToCents(value:string){if(!value)return null;if(!/^\d{1,9}(\.\d{1,2})?$/.test(value))throw new Error('Enter a valid quote (up to 9 digits and 2 decimals).');const [whole,fraction='']=value.split('.');return Number(whole)*100+Number(fraction.padEnd(2,'0'));}
export function validDate(value:string){if(!/^\d{4}-\d{2}-\d{2}$/.test(value)||value.startsWith('0000'))return false;const d=new Date(value+'T00:00:00Z');return !isNaN(d.valueOf())&&d.toISOString().slice(0,10)===value;}
export const pageSize=30;
export function pageNumber(v:unknown){const n=Number(v);return Number.isSafeInteger(n)&&n>0?Math.min(n,1000000):1;}
export function escapeLike(v:string){return v.replace(/[\\%_]/g,'\\$&');}
export function money(cents:number,currency:string){return new Intl.NumberFormat('en-CA',{style:'currency',currency,currencyDisplay:'code'}).format(cents/100);}
