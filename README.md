# oassis_app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.


## Admin Summary (C3)

The Admin Summary function provides campus-wide statistics for an inclusive date range.

**Function:** `public.admin_get_summary(p_start_date, p_end_date)`

**Parameters:**
- `p_start_date`: Starting date.
- `p_end_date`: Ending date.

**Returned values:**
- `total_questions`: Total recorded Student and Visitor questions.
- `unanswered_questions`: Questions explicitly marked unanswered.
- `popular_topics`: Top 10 keywords extracted from chat sessions.
- `positive_ratings`: Positive response ratings.
- `negative_ratings`: Negative response ratings.

**Security:**
- Requires Admin authorization through `public.is_admin()`.
- Student and Visitor access is denied.
- Execution is granted to authenticated users and service_role, with the Admin check enforced inside the function.

**Date handling:**
- Uses `Asia/Manila` for date boundaries.
- Includes the entire ending date.
- Rejects missing or reversed date ranges.

**Data limitation:**
Rated answer text is not returned because the current database schema does not establish a reliable relationship between rated response messages and Admin interaction-log answers. Do not infer or expose this relationship without a verified mapping.
