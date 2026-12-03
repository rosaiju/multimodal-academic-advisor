# A Multimodal AI Academic Advisor with Engine-Verified Answers

**Rohan Sainju · Emmanuel Adeleke · Sameer Shiwakoti · Joshua Akeredolu**
Department of Computer Science, Morgan State University, Baltimore, Maryland, USA
COSC 490 Senior Capstone, Fall 2026

> **All student data in this repository is fictional.** No real academic records are
> used anywhere. See [Section 7](#7-ethical-considerations).

**Jump to:** [Setup and running instructions](#6-setup-and-running-instructions) ·
[VM appliance](#61-option-a-import-the-vm-appliance-no-installs) ·
[References](#references)

---

## Abstract

Students who ask a chatbot about their degree progress risk getting an answer that is
fluent, confident and wrong: an invented course, a miscounted credit total, or a false
promise that they can graduate on time. We present a multimodal academic advisor that
accepts typed questions, spoken questions and uploaded transcripts (text, PDF or a
photo), and that cannot state a wrong academic fact. Its design separates
*understanding* from *computing*. A deterministic rules engine, built from Morgan State
University's official 2026–2028 Computer Science B.S. catalog, computes every credit
total, requirement and prerequisite. Language models only read inputs (a vision model
reads transcript photos; Google Gemini interprets questions) and write the reply from
the engine's facts. A consistency checker compares every model-written reply with the
engine's answer and discards it if any number, course code or eligibility claim
changed. Nothing a model extracts from a transcript counts until the student confirms
it. The system includes a degree-progress dashboard, a semester planner, a what-if
simulator, course comparison, deadlines and a voice advisor. It is covered by 1,347
backend and 59 frontend automated tests, and in live tests the checker caught Gemini
describing two blocked courses as available.

**Keywords:** academic advising, degree audit, large language models, hallucination
prevention, multimodal interfaces, speech recognition, human-in-the-loop

---

## 1 Introduction

Academic advising at a university depends on getting small facts exactly right: which
requirements are still open, whether a prerequisite is met, how many credits remain.
Advisors are scarce at registration time, so students increasingly ask general-purpose
chatbots, which answer degree questions confidently but without access to the
student's record or the catalog, and which are known to hallucinate [10].

Our goal was an advisor that is **as easy to talk to as a chatbot but as reliable as a
degree audit**. The student can:

- **upload a transcript** as text, a PDF, a DegreeWorks export, or a photo;
- **confirm** every course the system read, before anything counts;
- see **degree progress** (credits, met and open requirements, what to take next);
- **ask questions by typing or speaking** ("What do I still need to graduate?",
  "Can I take COSC 354?") and hear the answer read aloud;
- build a **semester plan**, run **what-if** scenarios ("what if I take COSC 220?"),
  explore which courses a course **unlocks**, **compare** courses, and see sourced
  registration **deadlines** with calendar export.

Our central design decision is that **the language model never computes degree
progress.** The rest of this document describes how that rule is enforced, how we
tested it, and how to run the system.

## 2 Related Work

**Degree-audit systems.** Commercial tools such as Ellucian Degree Works [5] compute
degree progress from institutional rules, but they offer forms rather than conversation
and cannot read a photographed transcript or answer a follow-up question.

**LLM chatbots and hallucination.** General-purpose assistants converse fluently but
produce unsupported statements [10]. Retrieval-augmented generation [12] reduces this
by giving the model source documents, but the model still composes the facts itself
and can still miscount or misread a rule. Tool-using models [17] call external
functions, but nothing stops them from contradicting the tool's result in the final
answer.

**Our approach** keeps the facts out of the model entirely: the engine computes the
answer first, the model only rewrites it, and a mechanical checker accepts the rewrite
only if it states exactly the same facts. A model failure therefore makes an answer
plainer, never wrong.

## 3 System Design

```
 Student ──► Transcript (text / PDF / photo)          Question (typed / spoken)
                  │                                          │
                  ▼                                          ▼
     Vision model reads rows                    Deepgram speech-to-text [4]
     (Qwen2.5-VL [2], local)                                 │
                  │                                          ▼
                  ▼                              Gemini [8] reads the question and
     Student reviews + CONFIRMS each row         conversation, picks what is asked
                  │                                          │
                  ▼                                          ▼
   ┌──────────────────────────────────────────────────────────────────────┐
   │  DETERMINISTIC ENGINE  (app/catalog, app/audit — no AI imports)       │
   │  Morgan 2026–2028 catalog (YAML) · requirement matching · prereq graph│
   │  → credits, open requirements, eligibility, plan, what-if             │
   └──────────────────────────────────────────────────────────────────────┘
                  │ facts + a complete, correct prepared answer
                  ▼
     Gemini writes a friendly reply from those facts only
                  │
                  ▼
     CONSISTENCY CHECKER: same numbers? same course codes? same eligibility?
           pass ──► "Written by Gemini · checked by the engine"
           fail ──► engine's answer, "Fallback · Gemini's answer failed the fact check"
           Gemini down ──► engine's answer, "Fallback · Gemini unavailable"
                  │
                  ▼
     Shown in the browser; optional read-aloud (Deepgram text-to-speech)
```

Four rules hold the design together:

1. **One source of truth.** The dashboard, the planner and the chat all call the same
   engine function on the same confirmed record, so they cannot disagree.
2. **Human confirmation.** Rows a model reads from a transcript are tagged
   `unverified_extraction` and cannot reach the engine until the student confirms them.
3. **Enforced separation.** `app/catalog/` and `app/audit/` may not import the AI
   layer. A test (`tests/test_no_llm_in_engine.py`) walks the import graph and fails
   the build if anyone tries.
4. **Works without AI.** With no API key, no model and no internet, every screen still
   works and every question is still answered correctly, by the engine.

**The catalog.** We encoded Morgan State's official 2026–2028 Undergraduate Catalog
[13–16] by hand into `data/catalog/morgan_cosc_bs_2026_2028.yaml`: 72 courses
(41 COSC) with their prerequisites and the requirement blocks. Every entry cites the
catalog page it came from. Where official pages contradict each other, we did not
guess; the item is left out and documented in
[`docs/catalog-open-questions.md`](docs/catalog-open-questions.md) for the department.

**Requirement matching.** A course may fit several requirement groups but count for
only one, so satisfying a block is an assignment problem, not a count. The engine uses
maximum bipartite matching (Kuhn's augmenting-path method [7, 11]) so an audit never
double-counts a course.

## 4 Implementation

| Layer | Technology | Where |
|---|---|---|
| Web API | Python 3.11–3.14, FastAPI [18], Pydantic [3] | `backend/app/main.py`, `backend/app/routers/` |
| Catalog + rules engine | Pure Python, YAML, schema-validated | `backend/app/catalog/`, `backend/app/audit/` |
| Transcript reading | pdfplumber, PyMuPDF; Qwen2.5-VL 3B via Ollama [2, 14] for photos | `backend/app/ingestion/`, `backend/app/llm/transcript_vision.py` |
| Advisor | Gemini `gemini-3.5-flash-lite` [8] (or a local Qwen2.5 [1] via Ollama) | `backend/app/advisor/` |
| Fact checker | Pure Python comparison of numbers, codes, titles, eligibility | `backend/app/advisor/consistency.py` |
| Voice | Deepgram Nova-3 streaming speech-to-text and text-to-speech [4] | `backend/app/speech/`, `/advisor/speak` |
| Frontend | React 19 [9], Vite 8 [20], Tailwind CSS 4 [19] | `frontend/src/` |
| Accounts | scrypt password hashing, signed JWT tokens, per-student authorization | `backend/app/auth/` |
| Tests | pytest, Vitest, Playwright browser walkthroughs | `backend/tests/`, `frontend/src/**/*.test.jsx` |

**How an advisor answer is made** (`backend/app/advisor/chat.py`):
1. `facts.py` runs the audit and planner on the student's confirmed record.
2. Gemini reads the question plus recent conversation and picks the intent (for
   example, "So I'm basically done then, right?" is a question about remaining
   requirements, not credits). Without a model, keyword routing does this.
3. `answers.py` writes a complete, correct answer from the facts, with no model.
4. Gemini rewrites it in plain language; `consistency.py::check_rephrasing` accepts the
   rewrite only if every figure, course code, course title, eligibility statement and
   refusal is unchanged. Crisis messages never go to a model; they get a fixed referral.

## 5 Evaluation

All results below were measured on this repository; none are estimates.

| What we checked | Result |
|---|---|
| Backend automated tests (engine, catalog, ingestion, advisor, checker, speech, auth) | **1,347 passed** |
| Frontend automated tests (Vitest) | **59 passed** |
| Continuous integration (Python 3.11 + 3.14, Node 22 + 24, lint, secrets scan) | 5/5 checks green on `main` |
| Fresh clone → one command → running app (Windows) | Ready in ~3 minutes, no configuration |
| Browser walkthrough of a fresh clone (register → upload → confirm → progress → advisor → plan → what-if → compare → deadlines) | 8/8 steps passed |
| VM appliance booted from the packed `.ova` disk (QEMU, same SATA/E1000 hardware) | App up in ~30 s; the same 8/8 browser steps passed |
| Transcript photo read by local vision model | 7/7 rows correct, all flagged for confirmation |
| Live Gemini, 8-question API conversation | 5 replies written by Gemini, 3 rejected by the checker (dropped figures or codes) |
| Live Gemini, 4 browser questions | 4/4 written by Gemini and passed the check |
| Checker catching a real model error | Caught Gemini calling two blocked courses (MATH 242, MATH 312) available |
| Voice | Deepgram verified with a human voice in Chrome; read-aloud returned real audio |

**Limitations.** The catalog is deliberately incomplete where official sources
conflict (see the open-questions file). The free Gemini tier is often busy (HTTP 503);
the system retries twice and then answers from the engine, labelled as a fallback.
Voice was tested in Chrome only. Reading transcript photos with a local model is slow
on a laptop CPU (about 35 s per page).

## 6 Setup and Running Instructions

There are three ways to run the project. **No API key is needed for any of them**:
without keys the advisor answers from the engine, and voice is off.

### 6.1 Option A: import the VM appliance (no installs)

The appliance is an Ubuntu 24.04 virtual machine with the app pre-installed. It starts
the app by itself on boot.

1. Install [VirtualBox](https://www.virtualbox.org/wiki/Downloads) 7.x.
2. Download `multimodal-academic-advisor.ova` (about 1 GB) from the
   [v1.0-final release](https://github.com/rosaiju/multimodal-academic-advisor/releases/tag/v1.0-final).
3. VirtualBox → **File → Import Appliance…** → choose the `.ova` → **Finish**.
4. Forward the web port once: select the VM → **Settings → Network → Adapter 1 →
   Expert → Port Forwarding → +**,Name `web`, Protocol `TCP`, Host IP `127.0.0.1`, Host Port `5173`, Guest IP {leave empty} , Guest Port `5173` → **OK**.
   (Or, with the VM off: `VBoxManage modifyvm "Multimodal Academic Advisor" --natpf1 "web,tcp,127.0.0.1,5173,,5173"`.)
5. Start the VM. Wait until the login prompt appears (about 30–60 seconds).
6. On your own computer (the host), open **<http://localhost:5173>**.

VM login: `student` / `advisor`. App folder: `/opt/advisor`. To add optional AI keys:
`nano /opt/advisor/backend/.env`, then `sudo systemctl restart advisor-backend`.
How the appliance is built: [`deploy/vm/README.md`](deploy/vm/README.md).

### 6.2 Option B: one command (Windows)

Prerequisites: [Python](https://www.python.org/downloads/) 3.11–3.14,
[Node.js](https://nodejs.org/) 20.19+ (22 LTS recommended), and Git.

```powershell
git clone https://github.com/rosaiju/multimodal-academic-advisor.git
cd multimodal-academic-advisor
.\scripts\start-demo.ps1
```

The script sets itself up: it creates `backend\.venv`, installs the Python and npm
packages, refuses ports that are already in use (and never stops another program),
starts both servers in their own windows, and prints `Ready: open
http://localhost:5173` once both answer. The first run takes a few minutes.

- Stop: `.\scripts\start-demo.ps1 -Stop` (stops only the windows it started)
- No AI at all, everything instant: `.\scripts\start-demo.ps1 -EngineOnly`
- Logs: `.demo\backend.log`, `.demo\frontend.log`
- If PowerShell refuses to run scripts:
  `Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned`

### 6.3 Option C: manual setup (Windows, macOS, Linux)

Two terminals, both starting from the repository root.

**Terminal 1: backend**

```bash
cd backend
python -m venv .venv                  # macOS/Linux: python3 -m venv .venv
.venv\Scripts\activate                # macOS/Linux: source .venv/bin/activate
pip install -e ".[dev,ingestion]"
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

**Terminal 2: frontend**

```bash
cd frontend
npm install
npm run dev
```

Open **<http://localhost:5173>**. The backend's health check is at
<http://127.0.0.1:8000/health>, and its interactive API docs at
<http://127.0.0.1:8000/docs>. Vite forwards `/api/*` to the backend, so start the
backend first.

### 6.4 Optional: turn on the AI features

Copy the example settings into **`backend/`** (the loader only reads `backend/.env`; a
`.env` at the repository root is silently ignored):

```bash
cd backend
cp ../.env.example .env               # Windows: copy ..\.env.example .env
```

| Feature | Setting in `backend/.env` | Without it |
|---|---|---|
| Gemini writes the answers | `LLM_PROVIDER=gemini`, `GEMINI_API_KEY=…` (free key at aistudio.google.com) | Engine writes the answers |
| Voice input and read-aloud | `DEEPGRAM_API_KEY=…` | No mic button; typing works |
| Read transcript **photos** | [Ollama](https://ollama.com) running, `ollama pull qwen2.5vl:3b`, `VISION_PROVIDER=ollama` | Upload the `.txt` or a text PDF instead |
| Stay signed in across restarts | `JWT_SECRET=` a long random string | Everyone is signed out on restart |

`start-demo.ps1` picks these up automatically. **Never commit `.env`**; CI fails any
pull request that adds one or contains a key.

### 6.5 Try it with the sample data

1. Click **Create an account** (any email such as `demo@example.com`, a 12+ character
   password).
2. Upload `data/samples/demo_transcript.txt` (or `demo_transcript.png` if vision is
   on) → **Read transcript** → **Confirm 7 courses**.
3. **Progress** shows 23 / 120 credits with COSC 220 recommended first.
4. **Ask the advisor**: "What do I still need to graduate?", then "So I'm basically
   done then, right?".
5. Try **Semester plan**, **What-if & unlocks** (enter `COSC 220`), **Compare
   courses** and **Deadlines**.

`data/samples/advanced_student_transcript.txt` shows a nearly finished student.

### 6.6 Run the tests

```bash
cd backend && pytest -q                       # 1,347 tests
cd frontend && npm test                       # 59 tests
cd backend && ruff check . && black --check . # lint, as CI runs it
cd frontend && npm run lint && npm run build
```

### 6.7 Troubleshooting

| Symptom | Fix |
|---|---|
| "Cannot reach the backend" / 502 in the browser | The backend is not running. Start it first (Option C), or `.\scripts\start-demo.ps1 -Stop` then run it again. |
| "Port 8000 is already in use" | Another copy is running. The script names the process; close it yourself. |
| Answers say "Computed by the engine" | Expected with no AI key; the answers are still correct. |
| A `.env` value has no effect | The file must be `backend/.env`, not at the repository root. |
| Signed out after every restart | Set `JWT_SECRET` in `backend/.env`. |
| PDF upload fails | Install with the extra: `pip install -e ".[dev,ingestion]"`. |
| `pip install` fails | Upgrade pip (`python -m pip install --upgrade pip`). Do not downgrade Python; 3.14 is supported. |
| Lands on Progress instead of Upload | That account already has a transcript. Register a new address. |
| VM: page does not load on the host | Wait a minute after boot; check VirtualBox → VM → Settings → Network → Port Forwarding has host 5173 → guest 5173. |

## 7 Ethical Considerations

We followed the ACM Code of Ethics and Professional Conduct [6], in particular
principles 1.2 (avoid harm), 1.3 (be honest and trustworthy) and 1.6 (respect
privacy):

- **No wrong facts.** Every academic statement comes from the engine; a model reply
  that changes a fact is discarded, and each answer is labelled with who wrote it.
- **Human in the loop.** Nothing a model reads from a transcript counts until the
  student confirms it.
- **Privacy.** All repository data is fictional, and no FERPA-covered record [21] was
  ever used. Account and record files are excluded from git. Audio is sent to Deepgram
  with model-training opt-out. API keys stay on the server and never reach the browser.
- **Wellbeing, not diagnosis.** Stress messages get supportive replies with the
  student's real numbers and a referral to an advisor and counselling. Crisis messages
  bypass the model and return a fixed referral. The system never infers emotion from
  a face and never promises a graduation date.
- **Honest about gaps.** Unclear catalog rules are left out and listed, not guessed.

## 8 Conclusion and Future Work

We built a multimodal advisor that reads transcripts, understands typed and spoken
questions, and answers in natural language without ever stating a fact the degree
engine did not compute. The checker turned model mistakes into plainer answers rather
than wrong ones. Future work: resolve the open catalog questions with the department
and encode the remaining requirement blocks; support more programs (adding one is a
new YAML file, no code change); test voice in Safari and Firefox; and run a usability
study with students and advisors.

## Team Contributions

| Member | Contributions |
|---|---|
| **Rohan Sainju** | Project lead; Morgan catalog encoding; degree-audit engine and requirement matching; conversational advisor and consistency checker; Gemini and Ollama integration; transcript vision; UI redesign; one-command start script; integration, testing and documentation |
| **Emmanuel Adeleke** | Voice input with Deepgram; speech-provider layer and benchmark; spoken course-code clarification; what-if simulator; course unlock explorer; live voice advisor with read-aloud |
| **Sameer Shiwakoti** | General-education catalog encoding; semester planner; course comparison; registration deadlines with calendar export; requirement explanations |
| **Joshua Akeredolu** | Frontend automated test suite (Vitest, React Testing Library) |

## Acknowledgments

We thank our COSC 490 instructor for guidance throughout the semester, and Morgan State
University for publishing the catalog this system is built on.

## References

[1] Qwen Team. 2024. Qwen2.5 Technical Report. arXiv:2412.15115. https://arxiv.org/abs/2412.15115

[2] Shuai Bai, Keqin Chen, Xuejing Liu, et al. 2025. Qwen2.5-VL Technical Report. arXiv:2502.13923. https://arxiv.org/abs/2502.13923

[3] Samuel Colvin and Pydantic contributors. 2026. Pydantic Documentation. Retrieved December 2, 2026 from https://docs.pydantic.dev

[4] Deepgram, Inc. 2026. Deepgram API Documentation: Speech-to-Text (Nova-3) and Text-to-Speech. Retrieved December 2, 2026 from https://developers.deepgram.com

[5] Ellucian Company LLC. 2026. Ellucian Degree Works. Retrieved December 2, 2026 from https://www.ellucian.com/solutions/ellucian-degree-works

[6] Association for Computing Machinery. 2018. ACM Code of Ethics and Professional Conduct. Retrieved December 2, 2026 from https://www.acm.org/code-of-ethics

[7] Thomas H. Cormen, Charles E. Leiserson, Ronald L. Rivest, and Clifford Stein. 2022. *Introduction to Algorithms* (4th ed.). MIT Press, Cambridge, MA.

[8] Google. 2026. Gemini API Documentation. Retrieved December 2, 2026 from https://ai.google.dev/gemini-api/docs

[9] Meta Platforms, Inc. 2026. React Documentation. Retrieved December 2, 2026 from https://react.dev

[10] Ziwei Ji, Nayeon Lee, Rita Frieske, Tiezheng Yu, Dan Su, Yan Xu, Etsuko Ishii, Ye Jin Bang, Andrea Madotto, and Pascale Fung. 2023. Survey of Hallucination in Natural Language Generation. *ACM Computing Surveys* 55, 12, Article 248 (2023), 38 pages. https://doi.org/10.1145/3571730

[11] Harold W. Kuhn. 1955. The Hungarian Method for the Assignment Problem. *Naval Research Logistics Quarterly* 2, 1–2 (1955), 83–97. https://doi.org/10.1002/nav.3800020109

[12] Patrick Lewis, Ethan Perez, Aleksandra Piktus, Fabio Petroni, Vladimir Karpukhin, Naman Goyal, Heinrich Küttler, Mike Lewis, Wen-tau Yih, Tim Rocktäschel, Sebastian Riedel, and Douwe Kiela. 2020. Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks. In *Advances in Neural Information Processing Systems 33 (NeurIPS 2020)*, 9459–9474.

[13] Morgan State University. 2026. Computer Science, B.S. In *Undergraduate Catalog 2026–2028*. Retrieved from https://catalog.morgan.edu/preview_degree_planner.php?catoid=28&poid=6521

[14] Morgan State University. 2026. Computer Science Curriculum Sequence. In *Undergraduate Catalog 2026–2028*. Retrieved from https://catalog.morgan.edu/preview_degree_planner.php?catoid=28&poid=6630

[15] Morgan State University. 2026. University General Education Requirements. In *Undergraduate Catalog 2026–2028*. Retrieved from https://catalog.morgan.edu/preview_degree_planner.php?catoid=28&poid=6522

[16] Morgan State University. 2026. Course Descriptions (prerequisites and terms offered). In *Undergraduate Catalog 2026–2028*. Retrieved from https://catalog.morgan.edu/preview_course_nopop.php?catoid=28

[17] Timo Schick, Jane Dwivedi-Yu, Roberto Dessì, Roberta Raileanu, Maria Lomeli, Luke Zettlemoyer, Nicola Cancedda, and Thomas Scialom. 2023. Toolformer: Language Models Can Teach Themselves to Use Tools. In *Advances in Neural Information Processing Systems 36 (NeurIPS 2023)*.

[18] Sebastián Ramírez. 2026. FastAPI Documentation. Retrieved December 2, 2026 from https://fastapi.tiangolo.com

[19] Tailwind Labs. 2026. Tailwind CSS Documentation. Retrieved December 2, 2026 from https://tailwindcss.com/docs

[20] Evan You and Vite contributors. 2026. Vite Documentation. Retrieved December 2, 2026 from https://vite.dev

[21] U.S. Department of Education. 2026. Family Educational Rights and Privacy Act (FERPA), 20 U.S.C. § 1232g; 34 CFR Part 99. Retrieved from https://studentprivacy.ed.gov/ferpa

---

## Appendix A: Repository Layout

```
backend/app/
  catalog/     Degree requirements: YAML schema, loader, registry, doctor CLI.  NO AI.
  audit/       Rules engine: requirement blocks, matching, prereq graph,
               planner, what-if, compare, deadlines.                             NO AI.
  ingestion/   Text, PDF, DegreeWorks and image transcript reading + confirmation.
  llm/         Provider-neutral model access (Gemini, Ollama, Anthropic, OpenAI).
  advisor/     facts.py, understanding.py, answers.py, chat.py, consistency.py.
  speech/      Deepgram / OpenAI speech-to-text, text-to-speech, live voice.
  auth/        Accounts, password hashing, tokens.
data/catalog/  Degree catalogs (source of truth).   data/samples/  Fictional transcripts.
frontend/src/  React app.        scripts/  start-demo.ps1.        deploy/vm/  VM appliance.
docs/          Advisor design, engine rules, catalog open questions, demo guides.
```

Runtime data (`backend/accounts/`, `backend/student_records/`, `backend/uploads/`)
is gitignored and has no undo; never run a glob delete against it.

## Appendix B: Inspecting and Adding a Catalog

```bash
cd backend
python -m app.catalog.doctor ../data/catalog/morgan_cosc_bs_2026_2028.yaml
python -m app.catalog.doctor ../data/catalog --strict
```

`doctor` validates a catalog file and prints it in plain English; it exits non-zero on
a dangling course reference. Its orphan-course warning on the Morgan catalog is
expected while open questions remain. To add a program, drop a new YAML file in
`data/catalog/` (format: `data/catalog/demo_university_cs.yaml`, fields:
`app/catalog/schema.py`). No code changes are needed.

## Appendix C: Provenance Tags

| Tag | Means | Can affect a degree audit? |
|---|---|---|
| `verified` | From the catalog or computed by the engine | Yes |
| `student_confirmed` | Read by a model, then confirmed by the student | Yes |
| `ai_suggested` | Model advice or phrasing | No |
| `unverified_extraction` | Read by a model, not yet confirmed | **No** |

Further reading: [`docs/advisor.md`](docs/advisor.md) (advisor design),
[`docs/engine-rules.md`](docs/engine-rules.md),
[`docs/FINAL_DEMO_GUIDE.md`](docs/FINAL_DEMO_GUIDE.md),
[`docs/KNOWN_ISSUES.md`](docs/KNOWN_ISSUES.md), [`CONTRIBUTING.md`](CONTRIBUTING.md).
