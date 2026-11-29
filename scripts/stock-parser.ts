// The stock productivity plugin's TASKS.md parser and writer, ported from its dashboard.html
// (`parseTaskMarkdown` and `toMarkdown`, productivity plugin skills/dashboard.html) for SPEC §4.10
// and the Phase 2 gate: `export_tasks_md()` output must parse with the stock regexes and survive a
// parse → write → parse round trip. Only the random task ids were removed; the regexes are verbatim.

export type StockTask = {
  title: string
  note: string
  checked: boolean
  subtasks: { text: string; checked: boolean }[]
  section: string
}
export type StockParse = { sections: { id: string; name: string }[]; tasks: Record<string, StockTask[]> }

export function taskSectionId(name: string): string {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
}

export function parseTaskMarkdown(content: string): StockParse {
  const resultSections: { id: string; name: string }[] = []
  const resultTasks: Record<string, StockTask[]> = {}
  let currentSectionId: string | null = null
  let currentTask: StockTask | null = null

  for (const line of content.split('\n')) {
    const headerMatch = line.match(/^## \*{0,2}(.+?)\*{0,2}$/)
    if (headerMatch) {
      if (currentTask && currentSectionId) {
        resultTasks[currentSectionId]!.push(currentTask)
        currentTask = null
      }
      const sectionName = headerMatch[1]!.trim()
      currentSectionId = taskSectionId(sectionName)
      if (!resultTasks[currentSectionId]) {
        resultSections.push({ id: currentSectionId, name: sectionName })
        resultTasks[currentSectionId] = []
      }
    } else if (currentSectionId && line.match(/^- \[[ xX]\]/)) {
      if (currentTask) resultTasks[currentSectionId]!.push(currentTask)
      const checked = line.match(/\[[xX]\]/) !== null
      const text = line.replace(/^- \[[ xX]\]\s*/, '')
      let title = text
      let note = ''
      const boldMatch = text.match(/^\*\*(.+?)\*\*(.*)$/)
      if (boldMatch) {
        title = boldMatch[1]!
        note = boldMatch[2]!.replace(/^\s*-\s*/, '').trim()
      }
      currentTask = { title, note, checked, subtasks: [], section: currentSectionId }
    } else if (currentTask && line.match(/^\s+- \[[ xX]\]/)) {
      const checked = line.match(/\[[xX]\]/) !== null
      const text = line.replace(/^\s+- \[[ xX]\]\s*/, '')
      currentTask.subtasks.push({ text, checked })
    }
  }
  if (currentTask && currentSectionId) resultTasks[currentSectionId]!.push(currentTask)
  return { sections: resultSections, tasks: resultTasks }
}

export function toMarkdown({ sections, tasks }: StockParse): string {
  let md = '# Tasks\n'
  for (const section of sections) {
    md += `\n## ${section.name}\n`
    for (const t of tasks[section.id] ?? []) {
      const checkbox = t.checked ? '[x]' : '[ ]'
      const note = t.note ? ` - ${t.note}` : ''
      md += `- ${checkbox} **${t.title}**${note}\n`
      for (const st of t.subtasks) md += `  - ${st.checked ? '[x]' : '[ ]'} ${st.text}\n`
    }
  }
  return md.trimEnd() + '\n'
}

/** Throws unless `md` parses into the four stock sections and round-trips without loss. */
export function assertStockRoundTrip(md: string): StockParse {
  const first = parseTaskMarkdown(md)
  const names = first.sections.map((s) => s.name)
  const expected = ['Active', 'Waiting On', 'Someday', 'Done']
  if (JSON.stringify(names) !== JSON.stringify(expected)) {
    throw new Error(`sections ${JSON.stringify(names)}, expected ${JSON.stringify(expected)}`)
  }
  const second = parseTaskMarkdown(toMarkdown(first))
  if (JSON.stringify(second) !== JSON.stringify(first))
    throw new Error('parse → write → parse changed the tasks')
  const taskLines = md.split('\n').filter((l) => /^- \[[ xX]\]/.test(l)).length
  const parsed = Object.values(first.tasks).reduce((n, ts) => n + ts.length, 0)
  if (taskLines !== parsed) throw new Error(`${taskLines} task lines but ${parsed} parsed tasks`)
  return first
}

// `tsx scripts/stock-parser.ts < tasks.md` checks a file from the command line.
if (import.meta.url === `file://${process.argv[1]}`) {
  const chunks: Buffer[] = []
  for await (const c of process.stdin) chunks.push(c as Buffer)
  const result = assertStockRoundTrip(Buffer.concat(chunks).toString('utf8'))
  for (const s of result.sections) console.log(`${s.name}: ${result.tasks[s.id]!.length}`)
}
