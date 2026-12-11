'use client';
import {createAuthClient} from '@neon/auth/next';
import {useState} from 'react';
import Link from 'next/link';
const client=createAuthClient();
export default function Login(){const [error,setError]=useState('');const [busy,setBusy]=useState(false);return <main className="login"><Link className="brand" href="/">◈ looma<span>.</span></Link><section className="panel"><p className="eyebrow">YOUR WORKSPACE</p><h1>Welcome to Looma</h1><p>Sign in with your verified Google account.</p><button className="button" disabled={busy} onClick={async()=>{setBusy(true);setError('');try{const r=await client.signIn.social({provider:'google',callbackURL:window.location.origin+'/dashboard'});if(r.error)throw new Error('Sign-in failed. Check Neon Auth configuration.');}catch{setError('Could not sign in. Verify Google provider and trusted origins in Neon.');}finally{setBusy(false)}}}>{busy?'Connecting…':'Continue with Google'}</button>{error&&<p role="alert">{error}</p>}<p className="small muted">Your Google password is never stored by Looma.</p></section></main>}
