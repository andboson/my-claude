# Shaping

**Shape** means: settle what the issue leaves open before anyone builds it. The issue sits in `shaping` (To Refine + `needs-design`) until the brief is written and the human approves it. How depends on what's open:

- **Only silent decisions, each with a clear default** → no grilling. Ask them in one round (format below), fold the answers into the brief, then ask for approval. When offering this, say why: "no grilling: 3 decisions, each with a default".
- **A real fork**: answers depend on each other, or a term or design choice needs settling → a grilling session. Call the Skill tool with `mattpocock-skills:grilling` and `mattpocock-skills:domain-modeling` (name not found: [skill names](skill-names.md)). That pair is all `/grill-with-docs` runs, so calling it directly keeps the loop going; `domain-modeling` writes `GLOSSARY.md` terms and ADRs as decisions land. When offering this, name the fork.

Every shaping question goes through the question tool, overriding grilling's text format: up to four questions per call (a bigger frontier takes several calls), two to four options each. Every question has a suggested answer: the first option, labelled "<answer> (Recommended)", with its reason in the option's description, so accepting it is one keypress; the alternatives follow, each with its trade-off. No question goes out without one; when you truly can't pick, say why in the question.

Done when no question is open. Then write or revise the brief (read [AGENT-BRIEF.md](../../triage/AGENT-BRIEF.md) first, unless this session already has) and offer the brief gate, showing the [change list](brief-changes.md) first. The brief's **Where to start** line follows the exception in AGENT-BRIEF.md.
