// GENERATED from packages/db/src/embedding.ts by scripts/sync-functions.ts. Do not edit; run `pnpm sync:functions`.
// Embedding provider module (SPEC §8.2). Runtime-neutral: plain fetch, key passed in.
// openai (default): text-embedding-3-small at 512 dimensions, matching the halfvec(512) columns.
// gte-small: a documented fallback at 384 dimensions; switching needs a column change and scripts/reembed.ts.

export type EmbeddingProviderName = 'openai' | 'gte-small'

export interface EmbeddingProvider {
  readonly name: EmbeddingProviderName
  readonly dimensions: number
  embed(texts: string[]): Promise<number[][]>
}

export const OPENAI_MODEL = 'text-embedding-3-small'
export const OPENAI_DIMENSIONS = 512

export function openAiProvider(apiKey: string, fetchImpl: typeof fetch = fetch): EmbeddingProvider {
  return {
    name: 'openai',
    dimensions: OPENAI_DIMENSIONS,
    async embed(texts) {
      if (texts.length === 0) return []
      const res = await fetchImpl('https://api.openai.com/v1/embeddings', {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: `Bearer ${apiKey}` },
        body: JSON.stringify({ model: OPENAI_MODEL, input: texts, dimensions: OPENAI_DIMENSIONS }),
      })
      if (!res.ok) {
        throw new Error(`OpenAI embeddings failed: ${res.status} ${await res.text()}`)
      }
      const body = (await res.json()) as { data: { index: number; embedding: number[] }[] }
      return body.data.sort((a, b) => a.index - b.index).map((d) => d.embedding)
    },
  }
}

/** Picks the provider from the environment, or null when no key is set (search then ranks on full text). */
export function providerFromEnv(env: (key: string) => string | undefined): EmbeddingProvider | null {
  const name = (env('EMBEDDING_PROVIDER') ?? 'openai') as EmbeddingProviderName
  if (name === 'openai') {
    const key = env('OPENAI_API_KEY')
    return key ? openAiProvider(key) : null
  }
  // gte-small runs on Supabase.ai inside Edge Functions only; it is wired up with the embed worker in Phase 3.
  return null
}

/** pgvector text form, which PostgREST casts to halfvec(512). */
export function toVectorLiteral(v: number[]): string {
  return `[${v.join(',')}]`
}
