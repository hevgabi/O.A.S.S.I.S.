# OASSIS

**Online AI Student Support Information System**, an AI campus companion app for STI Caloocan.
Built as the Software Engineering 1 (IT2004) capstone project.

OASSIS is a full application, not a plain Q&A bot. It talks to students like a friend who knows the campus: where the registrar is, when the exams are, what to wear, how to request records. It answers only from knowledge that an Admin has reviewed and published. When it does not know, it says so and sends the question to the Admin.

## Contents

- [Features](#features)
- [Tech stack](#tech-stack)
- [Project structure](#project-structure)
- [Database](#database)
- [Edge Functions](#edge-functions)
- [System flow](#system-flow)
- [How to run](#how-to-run)
- [Testing](#testing)
- [Deploying the backend](#deploying-the-backend)
- [Team](#team)

## Features

### Visitor (no sign-in)
- Chat with OASSIS about public campus information: directions, enrollment, exam schedules, FAQs.
- The chat is temporary. Nothing is saved except an anonymous question log for the Admin.
- Campus map with place search and directions.
- Active announcements appear as a banner in the chat.

### Student (signed in)
- Account activation with a one-time code issued by the Admin. There is no public sign-up.
- One persistent, Messenger-style conversation. The newest messages load first; older ones load when you scroll up.
- Edit or delete own messages (soft delete).
- Thumbs up / thumbs down on each OASSIS reply.
- Profile with nickname, "about me", photo and exam section, so OASSIS can greet by name and show the right exam schedule.
- Memory: OASSIS remembers up to 20 facts the Student shares. The Student can view, delete, or turn memory off.
- Personal messages (venting, crisis) are never logged for the Admin. Crisis messages get a fixed reply with hotline numbers.

### Admin
- **Knowledge base:** create, edit, publish, turn on/off, and delete entries. Entries can have an image, category, office, and expiry date. New content goes through `draft` / `pending_approval` before `published`.
- **Documents:** upload an official file (PDF, DOCX, CSV, TXT or MD, up to 20 MB). Gemini reads it once, in parts, and turns it into draft entries for review.
- **Unanswered inquiries:** questions OASSIS could not answer, grouped into suggested topics. Write an entry, then resolve the topic.
- **Interaction logs:** questions grouped by topic (title, summary, keywords) after a conversation has been quiet for 10 minutes.
- **Students:** import a student list (CSV), issue activation codes and password reset codes.
- **Announcements:** post with a start and end time, or end one early.
- **Summary:** question totals, unanswered count, Helpful / Not helpful ratings, top topics.

### Mascot
A fennec fox with a blue scarf, animated frame by frame. It says the latest reply in a speech bubble, shows a thought cloud while OASSIS is thinking, and changes mood with the conversation. It can be turned off from the chat header.

## Tech stack

| Layer | Technology |
|-------|------------|
| App | Flutter 3.44 (Dart SDK ^3.12): web, Android, iOS, desktop |
| Backend | Supabase: PostgreSQL, Auth, Storage, Row Level Security, Edge Functions (Deno / TypeScript) |
| AI | Google Gemini (`gemini-3.5-flash-lite` for replies, `gemini-embedding-001` for embeddings) |
| Search | pgvector + keyword search (hybrid retrieval) |
| Images | Cloudflare R2 (private bucket, signed links) |

Flutter packages: `supabase_flutter`, `file_picker`, `flutter_image_compress`, `shared_preferences`.

## Project structure

```
lib/
  main.dart               app start, Supabase setup, route guards
  app_routes.dart         route names
  models/                 chat, knowledge entry, inquiry, log, announcement, summary
  screens/                splash, entry (sign-in), activation, visitor chat,
                          student chat, profile, memory, campus map
  screens/admin/          knowledge base, documents, unanswered, logs,
                          students, import, announcements, summary
  services/               auth, chat, knowledge base, admin, profile,
                          announcements (each talks to Supabase)
  widgets/                chat bubbles, input, header, fox mascot, banner
  theme/                  colors (blue, brown, cream), typography, spacing
assets/                   logo, mascot frames, campus map, Plus Jakarta Sans font
test/                     Flutter widget and service tests
docs/                     backend service contracts and team handoff notes
supabase/
  migrations/             26 SQL files, applied in filename order
  functions/              Edge Functions (see below)
  seed.sql                development data for every role
  tests/access_checks.sql 298 database security and behavior checks
  evals/                  chatbot evaluation questions and runner
  rollback/               drops everything (development only)
  all_in_one_dev_setup.sql  rollback + migrations + seed in one file
```

## Database

PostgreSQL on Supabase. The schema follows the approved ERD and the OASSIS Data Dictionary. Details per migration are in [`supabase/README.md`](supabase/README.md). Every callable function is listed in [`docs/backend_service_contracts.md`](docs/backend_service_contracts.md).

### Tables

| Table | Purpose |
|-------|---------|
| `profiles` | Student and Admin accounts (email, student ID, role, status: `provisioned` / `active` / `disabled`) |
| `activation_codes` | One-time activation and reset codes (hash only) |
| `student_details` | Optional nickname, about me, photo, exam section, memory on/off |
| `student_memories` | Facts OASSIS remembers about one Student (max 20) |
| `conversations` | One conversation per Student |
| `messages` | Student messages and OASSIS replies (soft delete via `archived_at`) |
| `response_feedback` | Thumbs up / down, one per reply |
| `knowledge_entries` | Campus information OASSIS answers from |
| `knowledge_documents` | Uploaded official files and their reading progress |
| `knowledge_embeddings` | Vector embeddings of published entries |
| `knowledge_images` | Images stored in R2 (entry images and profile photos) |
| `unanswered_inquiries` | Questions OASSIS could not answer |
| `topic_suggestions` | Unanswered questions grouped into topics |
| `interaction_logs` | Logged campus questions (and answers) from Students and Visitors |
| `chat_sessions` | Context logs: title, summary, keywords per topic |
| `response_cache` | Cached answers to first questions, keyed by knowledge version |
| `reply_traces` | One trace per reply: method, sources, model, timing |
| `announcements` | Admin announcements with start and end time |

### Main relationships

```mermaid
erDiagram
    profiles ||--o| conversations : "has one (Student)"
    profiles ||--o| student_details : has
    profiles ||--o{ student_memories : has
    profiles ||--o{ activation_codes : has
    profiles ||--o{ announcements : posts
    conversations ||--o{ messages : contains
    messages ||--o| response_feedback : "rated by"
    messages ||--o{ unanswered_inquiries : "may create"
    messages ||--o{ interaction_logs : "may create"
    chat_sessions ||--o{ interaction_logs : groups
    knowledge_documents ||--o{ knowledge_entries : "source of"
    knowledge_entries ||--o| knowledge_embeddings : "embedded as"
    knowledge_images ||--o{ knowledge_entries : "shown with"
    topic_suggestions ||--o{ unanswered_inquiries : groups
```

Visitor questions have no profile, so `message_id` on `interaction_logs` and `unanswered_inquiries` can be null.

### Security

- **Row Level Security** is on for every table. A Student can only read and change their own conversation, messages, details and memories. The access checks include a test that one Student cannot read another Student's chat.
- **Students never write tables directly.** They call database functions (`send_student_message`, `get_my_messages`, `edit_my_message`, and others).
- **Server-only functions** (saving OASSIS replies, logging questions, retrieval) need the service role key, which only the Edge Functions have.
- Accounts are linked to Auth by email. Public sign-up is turned off in Supabase Auth.
- Rate limits: 20 messages a minute per Student, 20 a minute for all Visitors together.

## Edge Functions

| Function | What it does |
|----------|--------------|
| `chat-reply` | Answers a Student or Visitor message using published knowledge and Gemini. Saves the reply, logs the question, records unanswered inquiries, updates memories. |
| `activate-student` | Checks the activation code, creates the Auth account and marks the profile active. |
| `ingest-document` | Reads an uploaded file in parts (15 PDF pages at a time) and creates draft entries. |
| `build-logs` | Groups questions of conversations quiet for 10 minutes into context logs. Also groups unanswered questions into topics. |
| `entry-image` | Uploads and serves entry images and Student profile photos through Cloudflare R2. |

## System flow

### Student sends a message

```mermaid
sequenceDiagram
    actor S as Student
    participant App as Flutter app
    participant DB as Supabase DB
    participant F as chat-reply
    participant G as Gemini

    S->>App: types a message
    App->>DB: rpc send_student_message
    DB-->>App: saved message row
    App->>F: POST {message_id}
    F->>DB: load recent history, profile, memories
    Note over F: crisis or personal message: fixed or private reply, not logged
    F->>DB: check response_cache (first questions only)
    F->>G: embed the question
    F->>DB: match_knowledge (vector + keyword)
    F->>G: generate reply from matched entries
    F->>DB: record_oassis_response, log_student_question
    alt OASSIS could not answer
        F->>DB: record_unanswered_for_message
    end
    F->>DB: save memories, reply_traces
    F-->>App: reply + mood
    App-->>S: shows reply, fox reacts
    S->>App: thumbs up / down (optional)
    App->>DB: rpc submit_response_feedback
```

### Visitor sends a message

Same as above, except the app sends the text and recent history straight to `chat-reply`. Nothing is saved except an anonymous question log (and an unanswered inquiry if OASSIS could not answer). Visitors have no history, memory, or profile.

### Account activation

```mermaid
flowchart LR
    A[Admin imports student list] --> B[Provisioned profiles and codes created]
    B --> C[Admin gives the code to the Student]
    C --> D[Student enters email, code, new password]
    D --> E[activate-student checks the code]
    E --> F[Auth account created, profile active]
    F --> G[Student signs in and sets up profile]
```

### Knowledge base and unanswered questions

```mermaid
flowchart TD
    U[Admin uploads an official file] --> I[ingest-document reads it in parts]
    I --> D[Draft entries]
    M[Admin writes an entry manually] --> D
    D --> R[Admin reviews]
    R --> P[Published]
    P --> E[Embedded for search]
    E --> C[chat-reply uses it in answers]
    C -->|cannot answer| Q[Unanswered inquiry]
    Q --> T[build-logs groups into topics]
    T --> W[Admin writes an entry for the topic]
    W --> P
```

### Interaction logs

1. Each campus question is logged in `interaction_logs`. Personal messages are not.
2. When a Student conversation has been quiet for 10 minutes, `build-logs` takes its logged questions.
3. Gemini groups them by topic. Each topic becomes one context log with a title, summary, and keywords.
4. `build-logs` runs after each Student reply and when an Admin opens Logs. There is no scheduler.
5. The Admin searches the logs and opens one to see the questions and answers.

## How to run

### Requirements
- [Flutter](https://docs.flutter.dev/get-started/install) 3.44 or later (Dart SDK ^3.12)
- Chrome (for web) or an Android emulator / device
- A Supabase project with the database set up (see step 3)

### 1. Get the code

```bash
git clone https://github.com/hevgabi/O.A.S.S.I.S..git
cd O.A.S.S.I.S.
flutter pub get
```

### 2. Set the Supabase keys

Copy `env.example.json` to `env.json` and put in your project URL and publishable (anon) key:

```json
{
  "SUPABASE_URL": "https://<project-ref>.supabase.co",
  "SUPABASE_ANON_KEY": "<publishable key>"
}
```

`env.json` is git-ignored. Never put the service role key in the app.

### 3. Set up the database (first time only)

1. Supabase Dashboard > SQL Editor > New query.
2. Paste `supabase/all_in_one_dev_setup.sql` and run it. This **wipes and recreates** the OASSIS tables, so use it on a development project only.
3. Authentication > Sign In / Providers > Email: turn **off** "Allow new users to sign up". Leave anonymous sign-ins off.
4. To sign in as a seeded user, add an Auth user with the same email and tick *Auto Confirm User*: `admin@mail.com`, `student@mail.com`.

Step-by-step alternative: run each file in `supabase/migrations/` in filename order, then `supabase/seed.sql`.

### 4. Run the app

```bash
# web (Chrome)
flutter run -d chrome --dart-define-from-file=env.json

# Android emulator or device
flutter run --dart-define-from-file=env.json
```

Without `env.json` the app still opens, but it has no backend and cannot sign in or answer.

### 5. Build for the web

```bash
flutter build web --dart-define-from-file=env.json
python -m http.server 8098 --directory build/web
```

Then open http://localhost:8098.

## Testing

| What | Command |
|------|---------|
| Flutter tests | `flutter test` |
| Static analysis | `flutter analyze` |
| Edge Function tests | `deno test supabase/functions` |
| Database checks | run `supabase/tests/access_checks.sql` in the SQL Editor; the last row must read `ALL PASS` |
| Chatbot evaluation | `node supabase/evals/run_evals.mjs` (asks the live `chat-reply` the questions in `evals/cases.json`) |

## Deploying the backend

Uses the [Supabase CLI](https://supabase.com/docs/guides/cli).

```bash
supabase link --project-ref <project-ref>

supabase secrets set GEMINI_API_KEY=<key>
# optional: supabase secrets set GEMINI_MODEL=<model>
supabase secrets set R2_ACCOUNT_ID=<id> R2_BUCKET=<bucket> R2_ACCESS_KEY_ID=<id> R2_SECRET_ACCESS_KEY=<secret>

supabase functions deploy chat-reply
supabase functions deploy activate-student
supabase functions deploy ingest-document
supabase functions deploy build-logs
supabase functions deploy entry-image --no-verify-jwt
```

`entry-image` needs `--no-verify-jwt` because image tags cannot send a token; the function checks the caller itself. Supabase gives every Edge Function `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` automatically.

## Team

| Member | Role |
|--------|------|
| Almeñe, Fritz Gabriel M. | Project Lead, integration, UI design |
| Naval | Database and backend (Supabase) |
| Carretero | Authentication and Student chat |
| Bonifacio | Admin screens and documentation |
| Robion | UI/UX and Visitor chat |

STI College Caloocan, IT2004 Software Engineering 1.
