// Texto como literal de PowerShell. PowerShell también trata ‘ ’ ‚ ‛ como comilla simple: hay que doblarlas todas.
export const q = (s: string) => `'${s.replace(/['‘’‚‛]/g, (c) => c + c)}'`
