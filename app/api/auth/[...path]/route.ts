import {auth} from '@/lib/auth';
export async function GET(...args: Parameters<ReturnType<ReturnType<typeof auth>['handler']>['GET']>){return auth().handler().GET(...args)}
export async function POST(...args: Parameters<ReturnType<ReturnType<typeof auth>['handler']>['POST']>){return auth().handler().POST(...args)}
