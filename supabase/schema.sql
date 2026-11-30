-- Hand Off — database schema for Supabase (Postgres)
-- Paste this whole file into Supabase → SQL Editor → New query → Run.
-- Safe to re-run: it drops and recreates the app's own objects only.
--
-- Security model
--   • Every table has Row Level Security (RLS) on.
--   • A RESTRICTIVE policy on every table requires the session to be at
--     assurance level aal2, i.e. the user has passed two-factor (TOTP) sign-in.
--     A stolen password alone cannot read or write any classroom data.
--   • Teachers see only their own hand-offs. Substitutes see only hand-offs that
--     were shared with them, and can only change lesson progress, notes and
--     their own report.

-- ───────────────────────── Clean slate ─────────────────────────
drop table if exists public.lesson_notes cascade;
drop table if exists public.lessons      cascade;
drop table if exists public.reports      cascade;
drop table if exists public.materials    cascade;
drop table if exists public.handoffs     cascade;
drop table if exists public.profiles     cascade;
drop function if exists public.handle_new_user() cascade;
drop function if exists public.is_mfa() cascade;
drop function if exists public.is_teacher_of(uuid) cascade;
drop function if exists public.is_sub_of(uuid) cascade;
drop function if exists public.assign_substitute(uuid, text) cascade;
drop function if exists public.set_lesson_status(uuid, text, text) cascade;
drop function if exists public.seed_example_handoff() cascade;

-- ───────────────────────── Tables ─────────────────────────
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text not null,
  full_name   text not null default '',
  role        text not null default 'substitute' check (role in ('teacher','substitute')),
  school      text not null default '',
  classroom   text not null default '',
  created_at  timestamptz not null default now()
);

create table public.handoffs (
  id               uuid primary key default gen_random_uuid(),
  teacher_id       uuid not null references public.profiles(id) on delete cascade,
  teacher_name     text not null default '',
  substitute_id    uuid references public.profiles(id) on delete set null,
  substitute_name  text,
  status           text not null default 'draft' check (status in ('draft','shared')),
  school           text not null default '',
  address          text not null default '',
  room             text not null default '',
  grade            text not null default '',
  subject          text not null default '',
  day              date not null default current_date,
  start_time       text not null default '08:00',   -- "HH:mm", 24-hour
  end_time         text not null default '15:00',
  student_count    int  not null default 0,
  -- Free-form sections the teacher fills in. Shape: [{id,title,icon,items:[text],confidential}]
  sections         jsonb not null default '[]'::jsonb,
  -- [{id,name,role,phone}]
  contacts         jsonb not null default '[]'::jsonb,
  -- [{id,title,body}]
  procedures       jsonb not null default '[]'::jsonb,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index on public.handoffs (teacher_id);
create index on public.handoffs (substitute_id);

create table public.lessons (
  id              uuid primary key default gen_random_uuid(),
  handoff_id      uuid not null references public.handoffs(id) on delete cascade,
  position        int  not null default 0,
  start_time      text not null default '08:00',
  end_time        text not null default '08:30',
  title           text not null default '',
  subject         text not null default '',
  kind            text not null default 'New Material',
  objective       text not null default '',
  materials       text[] not null default '{}',
  instructions    text[] not null default '{}',
  early_finishers text not null default '',
  status          text not null default 'Not Started'
                  check (status in ('Not Started','In Progress','Completed','Partially Completed')),
  status_note     text not null default '',
  updated_at      timestamptz not null default now()
);
create index on public.lessons (handoff_id, position);

create table public.lesson_notes (
  id          uuid primary key default gen_random_uuid(),
  lesson_id   uuid not null references public.lessons(id) on delete cascade,
  author_id   uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body        text not null check (char_length(body) between 1 and 1000),
  created_at  timestamptz not null default now()
);

create table public.reports (
  id                 uuid primary key default gen_random_uuid(),
  handoff_id         uuid not null unique references public.handoffs(id) on delete cascade,
  substitute_id      uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  status             text not null default 'draft' check (status in ('draft','submitted')),
  understanding      text not null default '',
  struggled          text[] not null default '{}',
  review_note        text not null default '',
  behavior           text not null default '',
  incident           boolean not null default false,
  incident_type      text not null default '',
  incident_detail    text not null default '',
  behavior_comments  text not null default '',
  additional_notes   text not null default '',
  submitted_at       timestamptz,
  updated_at         timestamptz not null default now()
);

create table public.materials (
  id            uuid primary key default gen_random_uuid(),
  handoff_id    uuid not null references public.handoffs(id) on delete cascade,
  uploaded_by   uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  title         text not null check (char_length(title) between 1 and 120),
  kind          text not null default 'other'
                check (kind in ('lesson-plan','schedule','worksheet','seating-chart','other')),
  storage_path  text not null,
  filename      text not null,
  mime_type     text not null default 'application/octet-stream',
  size_bytes    bigint not null default 0,
  created_at    timestamptz not null default now()
);

-- ───────────────────────── API access ─────────────────────────
-- Signed-in users may reach these tables through the API; the row-level rules
-- below decide which rows. Anonymous (signed-out) visitors get nothing.
grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.profiles, public.handoffs, public.lessons,
  public.lesson_notes, public.reports, public.materials
  to authenticated;
revoke all on
  public.profiles, public.handoffs, public.lessons,
  public.lesson_notes, public.reports, public.materials
  from anon;

-- ───────────────────────── New-user trigger ─────────────────────────
-- Creates a profile when someone signs up. Name and role come from sign-up metadata.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name, role)
  values (
    new.id,
    lower(new.email),
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    case when new.raw_user_meta_data->>'role' = 'teacher' then 'teacher' else 'substitute' end
  );
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users for each row execute function public.handle_new_user();

-- ───────────────────────── Helpers ─────────────────────────
create function public.is_mfa() returns boolean
language sql stable as $$ select coalesce((auth.jwt()->>'aal') = 'aal2', false) $$;

create function public.is_teacher_of(h uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from handoffs where id = h and teacher_id = auth.uid())
$$;

create function public.is_sub_of(h uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from handoffs where id = h and substitute_id = auth.uid() and status = 'shared')
$$;

-- ───────────────────────── Row Level Security ─────────────────────────
alter table public.profiles     enable row level security;
alter table public.handoffs     enable row level security;
alter table public.lessons      enable row level security;
alter table public.lesson_notes enable row level security;
alter table public.reports      enable row level security;
alter table public.materials    enable row level security;

-- Two-factor gate on every table (restrictive = must pass IN ADDITION to the others).
create policy mfa_required on public.profiles     as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());
create policy mfa_required on public.handoffs     as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());
create policy mfa_required on public.lessons      as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());
create policy mfa_required on public.lesson_notes as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());
create policy mfa_required on public.reports      as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());
create policy mfa_required on public.materials    as restrictive to authenticated using (public.is_mfa()) with check (public.is_mfa());

-- profiles: read and edit your own. Role cannot be changed from the app.
create policy own_profile_read   on public.profiles for select to authenticated using (id = auth.uid());
create policy own_profile_update on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
revoke update on public.profiles from authenticated;
grant  update (full_name, school, classroom) on public.profiles to authenticated;

-- handoffs
create policy teacher_all on public.handoffs for all to authenticated
  using (teacher_id = auth.uid())
  with check (teacher_id = auth.uid()
              and exists (select 1 from profiles where id = auth.uid() and role = 'teacher'));
create policy sub_read on public.handoffs for select to authenticated
  using (substitute_id = auth.uid() and status = 'shared');

-- lessons (substitutes change progress through set_lesson_status below)
create policy teacher_all on public.lessons for all to authenticated
  using (public.is_teacher_of(handoff_id)) with check (public.is_teacher_of(handoff_id));
create policy sub_read on public.lessons for select to authenticated
  using (public.is_sub_of(handoff_id));

-- lesson notes: either side of the hand-off can read; substitutes and teachers can add.
create policy participants_read on public.lesson_notes for select to authenticated
  using (exists (select 1 from lessons l where l.id = lesson_id
                 and (public.is_teacher_of(l.handoff_id) or public.is_sub_of(l.handoff_id))));
create policy participants_add on public.lesson_notes for insert to authenticated
  with check (author_id = auth.uid() and exists (select 1 from lessons l where l.id = lesson_id
                 and (public.is_teacher_of(l.handoff_id) or public.is_sub_of(l.handoff_id))));

-- reports: the substitute writes; the teacher reads once submitted.
create policy sub_read   on public.reports for select to authenticated using (substitute_id = auth.uid());
create policy sub_insert on public.reports for insert to authenticated
  with check (substitute_id = auth.uid() and public.is_sub_of(handoff_id));
create policy sub_update on public.reports for update to authenticated
  using (substitute_id = auth.uid() and status = 'draft')
  with check (substitute_id = auth.uid() and public.is_sub_of(handoff_id));
create policy teacher_read on public.reports for select to authenticated
  using (status = 'submitted' and public.is_teacher_of(handoff_id));

-- materials
create policy teacher_all on public.materials for all to authenticated
  using (public.is_teacher_of(handoff_id)) with check (public.is_teacher_of(handoff_id) and uploaded_by = auth.uid());
create policy sub_read on public.materials for select to authenticated
  using (public.is_sub_of(handoff_id));

-- ───────────────────────── RPCs ─────────────────────────
-- Teacher assigns a substitute by email (the teacher can't browse other profiles).
create function public.assign_substitute(h uuid, sub_email text) returns text
language plpgsql security definer set search_path = public as $$
declare s profiles;
begin
  if not public.is_mfa() then raise exception 'Two-factor sign-in required'; end if;
  if not public.is_teacher_of(h) then raise exception 'Not your hand-off'; end if;
  select * into s from profiles where email = lower(trim(sub_email)) and role = 'substitute';
  if s.id is null then raise exception 'No substitute account uses that email yet'; end if;
  update handoffs set substitute_id = s.id, substitute_name = s.full_name, updated_at = now() where id = h;
  return s.full_name;
end $$;

-- Substitute updates a lesson's progress (and nothing else about it).
create function public.set_lesson_status(lesson uuid, new_status text, note text) returns void
language plpgsql security definer set search_path = public as $$
declare h uuid;
begin
  if not public.is_mfa() then raise exception 'Two-factor sign-in required'; end if;
  select handoff_id into h from lessons where id = lesson;
  if h is null or not (public.is_sub_of(h) or public.is_teacher_of(h)) then raise exception 'Not allowed'; end if;
  update lessons
     set status = new_status,
         status_note = case when new_status = 'Partially Completed' then coalesce(note, '') else '' end,
         updated_at = now()
   where id = lesson;
end $$;

-- Gives a teacher a complete example plan to explore or edit.
create function public.seed_example_handoff() returns uuid
language plpgsql security definer set search_path = public as $$
declare t profiles; h uuid;
begin
  if not public.is_mfa() then raise exception 'Two-factor sign-in required'; end if;
  select * into t from profiles where id = auth.uid() and role = 'teacher';
  if t.id is null then raise exception 'Only teachers can create hand-offs'; end if;

  insert into handoffs (teacher_id, teacher_name, school, address, room, grade, subject, day,
                        start_time, end_time, student_count, sections, contacts, procedures)
  values (t.id, t.full_name, 'Oakwood Elementary School', '1450 Oakwood Lane, Maplewood, OR 97205',
          'Room 204', '5th Grade', 'Math', current_date + 1, '08:00', '15:00', 24,
    '[
      {"id":"room","title":"Classroom & Location","icon":"room","confidential":false,"items":[
        "Room 204, second floor, B Wing. Take the stairs next to the library.",
        "Seating chart is in the red folder on the teacher desk.",
        "Restroom passes hang by the door. One student at a time."]},
      {"id":"rules","title":"Rules & Routines","icon":"rules","confidential":false,"items":[
        "Raise your hand before speaking.",
        "Transitions: ring the chime. Students freeze, face you, and wait.",
        "Line up by table groups: Cherries, Pears, Plums, Peaches."]},
      {"id":"needs","title":"Student Needs","icon":"needs","confidential":true,"items":[
        "Maya R.: extra time on written work; please do not cold-call.",
        "Jordan T.: uses a visual schedule. Preview transitions two minutes early.",
        "One student has a peanut allergy. Epinephrine kit is at the main office."]},
      {"id":"notes","title":"Notes from me","icon":"notes","confidential":false,"items":[
        "The class loves the fraction pizza song!",
        "Mr. Reyes next door (Room 206) is happy to help."]}
    ]'::jsonb,
    '[
      {"id":"office","name":"Main Office · Mrs. Park","role":"Open 7:30 AM to 4:30 PM","phone":"555-014-2200"},
      {"id":"reyes","name":"Marcus Reyes","role":"Neighboring teacher, Room 206","phone":"555-014-2206"},
      {"id":"nurse","name":"Nurse Kim Alvarez","role":"Health Office","phone":"555-014-2210"}
    ]'::jsonb,
    '[
      {"id":"fire","title":"Fire drill / evacuation","body":"Take the attendance clipboard. Exit by the B Wing east door to the blue line on the field. Count heads, raise the green card."},
      {"id":"lockdown","title":"Lockdown","body":"Lock the door, lights off, students to the reading nook away from windows. Stay silent until an administrator gives the all clear."},
      {"id":"medical","title":"Medical concern","body":"Call the Health Office at ext. 2210, then the main office. Never send an ill student alone."}
    ]'::jsonb)
  returning id into h;

  insert into lessons (handoff_id, position, start_time, end_time, title, subject, kind, objective, materials, instructions, early_finishers) values
  (h, 0, '08:00', '08:30', 'Morning Meeting & Attendance', 'Homeroom', 'Routine',
     'Settle students, take attendance, preview the day.',
     array['Attendance clipboard by the door'],
     array['Greet students at the door.', 'Submit attendance on the office tablet by 8:15.'], 'Silent reading from book bins.'),
  (h, 1, '08:30', '09:45', 'Adding Fractions', 'Math', 'New Material',
     'Add fractions with unlike denominators.',
     array['Worksheet 4B', 'Fraction strips (blue bin)'],
     array['Model 1/2 + 1/3 on the board.', 'Pairs do problems 1–8, then solo 9–12.'], 'Extra problems on the back.'),
  (h, 2, '10:30', '11:00', 'Recess & Snack', 'Break', 'Routine',
     'Outdoor play.', array['Recess bin'], array['You are on duty with Mr. Reyes.'], ''),
  (h, 3, '12:30', '13:15', 'Reading Journals', 'Reading', 'Independent Practice',
     'Read and write a three-sentence response.', array['Reading journals (blue crate)'],
     array['25 minutes silent reading.', 'Response: one fact, one question, one connection.'], 'Draw a scene from your book.'),
  (h, 4, '14:15', '15:00', 'Clean-Up & Dismissal', 'Homeroom', 'Routine',
     'Pack up and dismiss safely.', array['Dismissal list'],
     array['Bus riders go first; walkers leave at 2:55.', 'Submit your end-of-day report in the app.'], '');
  return h;
end $$;

grant execute on function public.assign_substitute(uuid, text)      to authenticated;
grant execute on function public.set_lesson_status(uuid, text, text) to authenticated;
grant execute on function public.seed_example_handoff()             to authenticated;

-- ───────────────────────── File storage ─────────────────────────
-- Private bucket. Files live at "<handoff id>/<file name>".
insert into storage.buckets (id, name, public, file_size_limit)
values ('materials', 'materials', false, 10485760)
on conflict (id) do update set public = false, file_size_limit = 10485760;

drop policy if exists "handoff files read"   on storage.objects;
drop policy if exists "handoff files write"  on storage.objects;
drop policy if exists "handoff files delete" on storage.objects;

create policy "handoff files read" on storage.objects for select to authenticated
  using (bucket_id = 'materials' and public.is_mfa()
         and (public.is_teacher_of(((storage.foldername(name))[1])::uuid)
              or public.is_sub_of(((storage.foldername(name))[1])::uuid)));
create policy "handoff files write" on storage.objects for insert to authenticated
  with check (bucket_id = 'materials' and public.is_mfa()
              and public.is_teacher_of(((storage.foldername(name))[1])::uuid));
create policy "handoff files delete" on storage.objects for delete to authenticated
  using (bucket_id = 'materials' and public.is_mfa()
         and public.is_teacher_of(((storage.foldername(name))[1])::uuid));
