import type { Config } from 'tailwindcss';
const config: Config = { content: ['./app/**/*.{js,ts,jsx,tsx,mdx}', './components/**/*.{js,ts,jsx,tsx,mdx}'], theme: { extend: { colors: { brand: { purple: '#54318C', midnight: '#30204F', lavender: '#B9A1E8', lilac: '#F1ECFA', teal: '#42A89A', amber: '#E9AE54' } } } }, plugins: [] };
export default config;
