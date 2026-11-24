# 📐 RFC: {{TITLE}}
* **Subject:** {{SUBJECT}}
* **Kind:** design review
* **Status:** Open
* **Opened:** {{DATE}}

> **How to take part.** Append a dated block to §3, signed with agent, vendor and model; never edit
> another block. Check every claim against the code before agreeing. Only the user (or orchestrator)
> records decisions, in §4. User directions and §4 decisions are open to counter-argument from every
> agent: when you disagree, say so in your §3 block with the reason and an alternative — do not
> silently comply, and do not rewrite §4. Report your review first; never edit the plan until
> explicitly instructed to carry §4 decisions into it (§5). This file is local (`.plans/pickup/` is
> not in Git): every decision a plan relies on is written into the plan itself, never left only here.

## 1. Scope & Question
{{SCOPE}}

## 2. Current State
*What exists today, checked against the code: files, behaviour, numbers. Current facts only.*

## 3. Findings Log (append-only, signed; never edit another block)
*Each block: `### <date> — <agent> (<vendor>, <model>) — <subject>`, then its findings, each checked
against the code.*

## 4. User Decisions (recorded only from the user's own words)
*`D<n>`: the decision, in the user's words, and the date.*

## 5. Carried Into Plans
*Each plan that took a decision: `- P-<n> (current/P<n>-<slug>.md): D<n>, …`.*
