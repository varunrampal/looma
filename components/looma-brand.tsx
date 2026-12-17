import Link from 'next/link';
export default function LoomaBrand({href='/',className=''}:{href?:string;className?:string}){return <Link href={href} className={`brand looma-brand ${className}`.trim()} aria-label="Looma home"><span className="brand-glyph" aria-hidden="true">&#9672;</span><span className="brand-word">looma<span>.</span></span></Link>}
