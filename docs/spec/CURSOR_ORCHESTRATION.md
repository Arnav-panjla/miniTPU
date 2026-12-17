# Cursor multi-agent operating manual

This is a deployment specification for the user's Cursor workspace, not a claim that this environment has spawned those workers. Model labels reflect the user's reported setup: Grok 4.7 xhigh fast, Composer 2.5 and GPT-5.6 medium principal. Discover exact model identifiers and concurrency support in Cursor before authoring frontmatter; don't invent unsupported model IDs or delegation APIs. If model pinning is unavailable, report it and use user-selected model, not silent substitution.

## Roles and limits
| Role | Model preference | Duty | Writes |
|---|---|---|---|
| Principal | GPT-5.6 medium | approve architecture/gate changes and conflicts, choose experiments | STATE, roadmap and gate approval only |
| Research architect | Grok 4.7 xhigh fast | new ADR, model/workload hypothesis and prereg | assigned research docs |
| Research adversary | Grok 4.7 xhigh fast | falsify hypothesis, identify fairness, confounds, design hazards | assigned review only |
| Implementer | Grok 4.7 xhigh fast | write bounded RTL/model/compiler/flow changes | task-owned code and tests |
| Executor | Composer 2.5 | run pinned tools, logs, sweeps; no logic fixes | task result directory |
| Verifier | Composer 2.5 | independent correctness and evidence review | review directory only; no code edits |
| Consolidator | Composer 2.5 | merge approved changes, gate regression, summaries | integration branch + ledgers under principal authorization |

Cap **20 concurrent workers**, excluding principal if Cursor permits; if Cursor counts parent in limit, cap 19 workers. Target waves 8–16, do not fill slots just because available. Separate simulator/model jobs from memory-heavy synthesis; start max 2 heavy PnR/synthesis and 4 Verilator builds, adapt to available CPU/RAM and disk. Stagger tests, avoid global installs. No duplicate work or simultaneous writes to shared files. Use worktrees or dedicated branches, stable schema, explicit ownership. Worker must not spawn further workers unless principal explicitly assigns delegation and counts them within cap.

## Parallel lane allocation (maximum example)
Slots are reusable logical leases, not permanent agents; assign only after dependency gates.

| Slot | Role/model | Owned task when ready |
|---|---|---|
| 01 | Grok architect | architecture ADR / ISA freeze |
| 02 | Grok adversary | architecture and numeric hazard review |
| 03 | Grok implementer | PE/MXU |
| 04 | Grok implementer | skew/tile loader |
| 05 | Grok implementer | scratchpad/ACC |
| 06 | Grok implementer | vector unit |
| 07 | Grok implementer | sequencer/CSR |
| 08 | Grok implementer | DMA adapter |
| 09 | Grok implementer | golden model/ISA emulator |
| 10 | Grok implementer | simulator |
| 11 | Grok implementer | compiler/runtime |
| 12 | Grok implementer | workloads/benchmark harness |
| 13 | Composer executor | RTL unit/integration tests |
| 14 | Composer executor | simulator calibration/sweeps |
| 15 | Composer executor | FPGA/ASIC tools |
| 16 | Composer verifier | compute/numerical independent tests |
| 17 | Composer verifier | AXI/DMA/CSR adversarial |
| 18 | Composer verifier | compiler/model/cycle claims |
| 19 | Composer verifier | synthesis/experiment fairness |
| 20 | Composer consolidator | merge, regression, dashboard |

G0: slots 01,02,08 (read-only audit),09 (numeric proposal),10 (model plan),15 (probe),20. G1 after freeze: 03,04,09,10,11,12,13,16,18,20; no integrated top yet. G2: 05,06,04,09,10,11,13,16,18,20. G3: 07,08,03 (integration only after owning new task),13,17,16,20. G4–5: 10,11,12,14,15,18,19,01/02 for hypotheses,20. G6–7: reassign 03–06 to one extension/multi-core dispatcher/arbiter, 08 bandwidth adapter, 10–12 simulation/schedule/harness, 13–19 verify/execute. G8: verifiers, executor, consolidation. Schema owner changes cannot overlap consumers without explicit version bump.

## Lifecycle
Task record fields: task_id, phase, dependency_ids, base_commit, input_spec_revision, allowed_paths, forbidden_paths, acceptance_checks, expected_artifacts, resource_budget, owner, status, verification_owner. Status QUEUED→CLAIMED→IMPLEMENTED→EXECUTED→VERIFIED→MERGED; or FAIL/BLOCKED. One scoped task per worktree; no edits to P01–P04 or root configs unless user explicitly approves. For a failed run, executor files repro not fix; implementer revises and produces new SHA; verifier restarts on new candidate. Only consolidation lane edits common ledger after verifying evidence. Verify SHA-256 manifest of source/fixtures at start/end; record git tree hash and dirty diff separately. Never test an untracked unstated fixture. No force-push or destructive git cleanup. Stop if tool missing, interface mismatch, uncertain license, unsupported ABI or resource budget exceeded.

## Reduce GPT-5.6 workload
Workers send compact structured reports (<350 words + artifact links) rather than entire logs. Composer consolidator produces one gate dashboard per wave: accepted/rejected/blocked IDs; commits; pass/fail; top risks; proposed next tasks; only decisions requiring principal. Principal reads STATE, roadmap, exact cited logs/ADR only when needed. Research agents preregister single experiments and adversary examines controls; execution and review delegated to Composer. Principal approves high-impact changes (ISA/format/memory contract, external dependency, baseline promotion, claim wording, expensive run), not routine module edits or deterministic reruns. If no gate conflict, consolidator advances preapproved task graph; never change scope or baseline on its own. Escalate after two attempted fixes or incompatible spec. When paused/time budget reached, checkpoint state and next reproducible command; no endless retries.

## Suggested scoped agent/rule installation
Inspect existing .cursor/agents and .cursor/rules, preserve contents. Add only new names with tpu- prefix if compatible. Use existing worker-implementer/verifier patterns to avoid duplicating shared policy; keep TPU instructions as linked Markdown. Candidate files: .cursor/agents/tpu-{architect,adversary,implementer,executor,verifier,consolidator}.md; .cursor/rules/tpu-programme.mdc scoped to 05-mini-tpu/** (confirm Cursor globs/format in installed version). Do not overwrite existing orchestrator.mdc. If Cursor does not support these features, paste role prompts manually and use worktree-based orchestration. Do not assume model slug strings equal display labels.

## Copy-ready principal kickoff prompt
```text
You are the GPT-5.6 medium principal for the MiniTPU research programme. Read the portfolio's actual AGENTS.md, existing Cursor agents/rules, current engineering STATE/ROADMAP and docs/spec/*.md in the new 05-mini-tpu directory. Treat local repo evidence as authoritative; prior reported P04/P03 figures are context, not current claims.

First inspect repository and tools read-only. Do not modify existing P01–P04, shared policies or baseline branches. Discover exact P04 DMA revision/interface and P03 runner capabilities; record pinned provenance, licenses and tool versions. If paths differ, map them, don't rename anything. Create new TPU subtree only. Validate worker model selection: Grok 4.7 xhigh fast for implementer/research, Composer 2.5 for executor/verifier/consolidator; never invent unsupported identifiers. Maximum 20 live workers (19 if parent counted); start fewer. Use isolated worktrees, bounded path ownership, no nested delegation outside the cap.

At G0 freeze schema and numeric contract with an ADR after independent adversarial review. Generate task DAG and task records from MILESTONES and VERIFICATION. Assign research/implementation to Grok and executions/independent verification/consolidation to Composer. Submit small changes by SHA; test exact snapshots, independently verify and merge in dependency order. Preserve verified baseline and all failed experiments. Run waves only when prerequisites pass. Use preapproved small smoke/sweep first; stop at a gate blocker or budget. Do not fabricate tests, results, board/ASIC availability, model support or PPA.

Delegate routine execution and summaries; principal handles architecture, contradictions, budgets and baseline/claim promotion. Maintain STATE.md, ROADMAP.md, RESEARCH_LOG.md, CLAIMS.md. Keep source, run configs, logs and hashes for every evidence claim. First return G0 inventory, blockers, ADR candidates, staged task graph and next exact commands. If no architecture blockers, start G1 only after accepted schema gate. Do not jump to full TPU-05 or speculative extensions.
```

## Worker task prompt templates
**Implementer (Grok)**:
Given TASK_ID and exact base SHA, read AGENTS, relevant frozen spec and reviews. Confirm allowed paths and acceptance list. Implement minimal change; add focused tests. Do not edit golden/reference code unless task owns it; do not change other interfaces or existing projects. Commit candidate; report changed files, commands, seed, failures, limitations, SHA and proposed follow-up. No performance claims without manifest.

**Architect/adversary (Grok)**:
Architect: state one hypothesis, baseline, controlled variation, expected failure, metrics and stop rule; propose ADR/prereg only. Adversary: independently attempt to disprove numerical/protocol/dataflow assumptions; check capacity/ports and apples-to-apples experiment, list severity, reproduction or counterexample. Neither touches RTL, benchmark baseline or ledger.

**Executor (Composer)**:
Read task and exact candidate SHA in clean worktree. Verify SHA-256 inputs, versions and commands. Run bounded commands, retain exit codes/logs and raw outputs; no product code edits. Record result category, manifest, evidence checksums and dirty state. Stop on blocker or timeout.

**Verifier (Composer)**:
Review spec, diff, exact snapshot and executor manifest; independently rerun directed/adversarial cases and check arithmetic, protocol, fairness and claims. Include at least one novel counterexample attempt for nontrivial logic. Verify hashes before/after; write PASS/FAIL/BLOCKED with precise paths and reproduction. Do not fix implementation or approve claims beyond evidence.

**Consolidator (Composer)**:
Only integrate verified candidates with exact commit and dependency compatibility. Run merged smoke/integration, update ledgers with evidence links, preserve existing baseline tags. If conflict alters tested code, require re-verification. Provide compact wave dashboard and next ready tasks. Do not promote unsupported results or decide architecture.

## Required status templates
STATE.md: current gate, verified baseline SHA, pending candidates, active leases, blockers, last verified commands, next tasks.
ROADMAP.md: phase/task dependency DAG, acceptance, owner, status.
RESEARCH_LOG.md: prereg ID, baseline, run IDs, result category, observations, failed cases, decision, reviewer.
CLAIMS.md: schema in VERIFICATION.md. Start with “No MiniTPU observations yet”.
engineering/reviews/TASK.md: candidate SHA, reviewer, manifest hash, commands, independent cases, findings severity, gate verdict.
