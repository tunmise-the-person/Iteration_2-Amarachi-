'use client';
import { useState, type FormEvent } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { ArrowRight, Eye, EyeOff, LockKeyhole, Mail, UserRound } from 'lucide-react';
import Logo from '@/components/Logo';
import { createClient } from '@/lib/supabase/client';

type Mode = 'login' | 'signup';
export default function AuthForm({ mode }: { mode: Mode }) {
  const [name, setName] = useState(''); const [email, setEmail] = useState(''); const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false); const [busy, setBusy] = useState(false); const [message, setMessage] = useState('');
  const router = useRouter(); const isSignup = mode === 'signup';
  async function submit(e: FormEvent) {
    e.preventDefault(); setBusy(true); setMessage('');
    try {
      const supabase = createClient();
      if (isSignup) {
        const { data, error } = await supabase.auth.signUp({ email, password, options: { data: { full_name: name.trim() }, emailRedirectTo: `${window.location.origin}/auth/callback` } });
        if (error) throw error;
        if (data.session) router.push('/dashboard');
        else setMessage('Your account has been created. Check your email to confirm your address, then sign in.');
      } else {
        const { error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) throw error;
        router.push('/dashboard'); router.refresh();
      }
    } catch (err) { setMessage(err instanceof Error ? err.message : 'Something went wrong. Please try again.'); }
    finally { setBusy(false); }
  }
  return <main className="auth-page"><div className="auth-top"><Link href="/" aria-label="Study Group home"><Logo/></Link><span>{isSignup ? 'Already have an account?' : 'New to Study Group?'} <Link href={isSignup ? '/login' : '/signup'}>{isSignup ? 'Sign in' : 'Create an account'}</Link></span></div>
    <section className="auth-card"><div className="auth-icon">✦</div><span className="eyebrow">YOUR STUDY JOURNEY STARTS HERE</span><h1>{isSignup ? 'Create your account' : 'Welcome back'}</h1><p>{isSignup ? 'Build consistency with people who are working towards their goals too.' : 'Sign in to reconnect with your goals and your people.'}</p>
      <form onSubmit={submit} className="auth-form">
        {isSignup && <label>Full name<div className="input-wrap"><UserRound size={18}/><input required autoComplete="name" value={name} onChange={e=>setName(e.target.value)} placeholder="e.g. Ada Okafor"/></div></label>}
        <label>Email address<div className="input-wrap"><Mail size={18}/><input required type="email" autoComplete="email" value={email} onChange={e=>setEmail(e.target.value)} placeholder="you@example.com"/></div></label>
        <label>Password<div className="input-wrap"><LockKeyhole size={18}/><input required minLength={8} type={showPassword?'text':'password'} autoComplete={isSignup?'new-password':'current-password'} value={password} onChange={e=>setPassword(e.target.value)} placeholder="At least 8 characters"/><button type="button" className="password-toggle" onClick={()=>setShowPassword(v=>!v)} aria-label={showPassword?'Hide password':'Show password'}>{showPassword?<EyeOff size={17}/>:<Eye size={17}/>}</button></div></label>
        {message && <div className="auth-message" role="status">{message}</div>}
        <button className="button auth-submit" disabled={busy}>{busy ? 'Please wait…' : isSignup ? 'Create account' : 'Sign in'} <ArrowRight size={17}/></button>
      </form><div className="auth-terms">By continuing, you agree to use Study Group respectfully and keep your learning community supportive.</div>
    </section><div className="auth-bottom">Small progress is still progress. <span>💜</span></div>
  </main>;
}
