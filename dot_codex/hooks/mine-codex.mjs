// Codex rollout adapter. Extraction and capture policy stay in ai-brain.
import { existsSync, readFileSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, join } from 'node:path';
import { pathToFileURL } from 'node:url';

// T3 Code archives a finished child session at once, so by the time this
// detached miner runs the rollout has often left the dated sessions tree.
export function readTranscript(path, hook, archive = join(homedir(), '.codex/archived_sessions')) {
  const archived = join(archive, basename(path));
  try {
    return readSession(existsSync(path) ? path : archived, hook);
  } catch (error) {
    // The move can also land between the check and the read.
    if (error.code !== 'ENOENT' || !existsSync(archived)) throw error;
    return readSession(archived, hook);
  }
}

export function readSession(path, hook) {
  const events = [], fallback = [];
  let id = hook.session_id, cwd = hook.cwd, endedAt = 0;
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    let entry;
    try { entry = JSON.parse(line); } catch { continue; }
    if (!entry || typeof entry !== 'object') continue;
    const p = entry.payload;
    if (!p || typeof p !== 'object') continue;
    endedAt = Math.max(endedAt, Date.parse(entry.timestamp) || 0);
    if (entry.type === 'session_meta') {
      id ||= p.id || p.session_id;
      cwd ||= p.cwd;
      if (p.parent_thread_id || p.source?.subagent) return null;
    }
    // Event messages exclude system/developer instructions and tool output.
    // Prefer them over response_item copies so each message is counted once.
    if (entry.type === 'event_msg' && ['user_message', 'agent_message'].includes(p.type)
        && typeof p.message === 'string' && p.message.trim()) {
      events.push({role: p.type === 'user_message' ? 'user' : 'assistant', text: p.message});
    }
    if (entry.type === 'response_item' && p.type === 'message'
        && ['user', 'assistant'].includes(p.role) && Array.isArray(p.content)) {
      const text = p.content.filter(b => ['input_text', 'output_text', 'text'].includes(b.type))
        .map(b => b.text || '').join('\n').trim();
      if (text) fallback.push({role: p.role, text});
    }
  }
  if (typeof id !== 'string' || !id) return null;
  return {id, cwd, endedAt: endedAt || statSync(path).mtimeMs,
    messages: events.length ? events : fallback};
}

async function main() {
  const hook = JSON.parse(readFileSync(0, 'utf8'));
  if (!hook || typeof hook.transcript_path !== 'string') return;
  const session = readTranscript(hook.transcript_path, hook);
  if (!session || session.messages.length < 6) return;
  const moduleOf = name => import(pathToFileURL(join(homedir(), 'projects/ai-brain/scripts/miner', name)).href);
  const {loadEnv} = await moduleOf('env.ts');
  const {projectOf} = await moduleOf('cursor.ts');
  const {renderTranscript, withoutInjectedContext} = await moduleOf('transcript.ts');
  const {EXTRACTOR_VERSION, extractCandidates, labelFor} = await moduleOf('extract.ts');
  const {minedSessions, captureThought, recordMined, searchNeighbours} = await moduleOf('ledger.ts');
  // The judge, project hint and ledger rules live in ai-brain's shared loop, so
  // Codex sessions stop storing paraphrased duplicates the Claude tail now skips.
  const {judgeCandidate, storeCandidates} = await moduleOf('dedupe.ts');
  loadEnv();
  const apiKey = process.env.OPENAI_API_KEY;
  if (!apiKey) return;
  const dryRun = process.argv.includes('--dry-run');
  const corpus = 'codex';
  if ((await minedSessions(corpus, EXTRACTOR_VERSION)).has(session.id)) return;
  const project = projectOf(session.cwd || '') || '(unattributed)';
  const validFrom = new Date(session.endedAt).toISOString();
  // Codex opens a rollout with the AGENTS.md files as a user turn; the name is the first thing the user said.
  // An ai-brain checkout older than this adapter has no such filter, and then names as before.
  const spoken = withoutInjectedContext?.(session.messages) ?? session.messages;
  const name = spoken.find(m => m.role === 'user')?.text.slice(0, 120) || '(untitled)';
  const candidates = await extractCandidates({apiKey,
    transcript: renderTranscript(session.messages), project: labelFor(project),
    conversationName: name, date: validFrom.slice(0, 10)});
  const {stored, skipped, failed} = await storeCandidates(
    {candidates, sessionId: session.id, project, validFrom, dryRun, corpus, sourceTag: 'codex-tail'},
    {search: content => searchNeighbours(content, {limit: 5, minSimilarity: 0.6}),
      judge: (candidate, neighbours) => judgeCandidate({apiKey, candidate, neighbours}),
      capture: captureThought, record: recordMined,
      log: line => console.log(line), error: line => console.error(line)});
  console.log(`${dryRun ? '[dry] ' : ''}${stored}/${candidates.length} codex ${session.id}` +
    (skipped ? ` · ${skipped} dup` : '') + (failed ? ` · ${failed} failed, left unmined` : ''));
  // Codex has no scheduled sweep yet, so a failed session is only retried by hand.
  if (failed) process.exitCode = 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(error.message); process.exitCode = 1; });
}
