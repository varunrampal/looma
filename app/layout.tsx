import './globals.css';
import type {Metadata} from 'next';
export const metadata:Metadata={title:{default:'Looma | Lead management for home services',template:'%s | Looma'},description:'Organize enquiries and keep your home service sales pipeline in view.'};
export default function Layout({children}:{children:React.ReactNode}){return <html lang="en"><body>{children}</body></html>}
