import 'server-only';
export function invitationMessage(email:string,business:string,role:string){
 const origin=new URL(process.env.SITE_URL||'http://localhost:3000');
 if(origin.protocol!=='https:'&&!(origin.protocol==='http:'&&origin.hostname==='localhost'))throw new Error('Invalid SITE_URL');
 const link=new URL('/dashboard',origin).href;
 const subject='Your Looma workspace invitation';
 const body=`You have been invited to join ${business} on Looma as ${role}.\n\nOpen ${link} and sign in with the Google account matching this email address. Select Accept invitation. Your invitation expires after 7 days.\n\nIf you did not expect this invitation, ignore this email.`;
 return {subject,body,mailto:`mailto:${encodeURIComponent(email)}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(body)}`};
}
export async function deliverInvitation(email:string,message:ReturnType<typeof invitationMessage>){
 const key=process.env.RESEND_API_KEY,from=process.env.INVITE_FROM_EMAIL;
 if(!key||!from)return false;
 try{const response=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json'},body:JSON.stringify({from,to:[email],subject:message.subject,text:message.body}),signal:AbortSignal.timeout(10000)});return response.ok;}catch{return false;}
}
