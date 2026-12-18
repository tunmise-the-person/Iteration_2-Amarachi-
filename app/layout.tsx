import type { Metadata } from 'next';
import './globals.css';
export const metadata: Metadata = { title: 'STUDY GROUP — Learn Together. Stay Accountable.', description: 'A collaborative academic accountability platform for university students.' };
export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) { return <html lang="en"><body>{children}</body></html>; }
