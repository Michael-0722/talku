-- ============================================================================
-- Talku — Supabase Schema, RLS Policies, Storage & Realtime
-- Run this in your Supabase SQL Editor (Project -> SQL Editor -> New Query)
-- ============================================================================

-- 1. PROFILES
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  email text not null,
  bio text not null default 'Available for calls',
  avatar_url text,
  invite_code text not null unique,
  fcm_token text,
  voip_token text,
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- Authenticated users can search profiles by name, email, or invite_code
create policy "Authenticated users can view profiles"
  on public.profiles for select
  to authenticated
  using (true);

create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Auto-create profile with a unique TALKU-XXXX invite code on signup
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  generated_code text;
begin
  generated_code := 'TALKU-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 4));
  insert into public.profiles (id, display_name, email, invite_code)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(new.email, '@', 1)),
    coalesce(new.email, ''),
    generated_code
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 2. FRIENDSHIPS (Connect by Name, Email, or Invite Code)
create table if not exists public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  addressee_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  constraint no_self_friendship check (requester_id <> addressee_id)
);

create unique index if not exists friendships_unique_pair
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

alter table public.friendships enable row level security;

create policy "Users can view their own friendships"
  on public.friendships for select
  to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);

create policy "Users can send connection requests"
  on public.friendships for insert
  to authenticated
  with check (auth.uid() = requester_id and status = 'pending');

create policy "Addressee can accept or decline requests"
  on public.friendships for update
  to authenticated
  using (auth.uid() = addressee_id)
  with check (auth.uid() = addressee_id);

create policy "Participants can remove friendships"
  on public.friendships for delete
  to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);

-- Helper: check if two users have an accepted friendship
create or replace function public.are_friends(user_a uuid, user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.friendships
    where status = 'accepted'
      and (
        (requester_id = user_a and addressee_id = user_b)
        or (requester_id = user_b and addressee_id = user_a)
      )
  );
$$;

-- 3. MESSAGES (1-on-1 Real-Time Chat)
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  receiver_id uuid not null references public.profiles(id) on delete cascade,
  content text not null default '',
  media_url text,
  media_type text not null default 'text' check (media_type in ('text', 'image', 'audio')),
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists messages_conversation_idx
  on public.messages (least(sender_id, receiver_id), greatest(sender_id, receiver_id), created_at desc);

create index if not exists messages_unread_receiver_idx
  on public.messages (receiver_id, created_at desc)
  where read_at is null;

alter table public.messages enable row level security;

create policy "Users can read their own messages"
  on public.messages for select
  to authenticated
  using (auth.uid() = sender_id or auth.uid() = receiver_id);

create policy "Accepted friends can send messages"
  on public.messages for insert
  to authenticated
  with check (
    auth.uid() = sender_id
    and public.are_friends(sender_id, receiver_id)
  );

create policy "Receiver can mark messages as read"
  on public.messages for update
  to authenticated
  using (auth.uid() = receiver_id)
  with check (auth.uid() = receiver_id);

-- 4. CALLS (Audio & Video Call History)
create table if not exists public.calls (
  id uuid primary key default gen_random_uuid(),
  caller_id uuid not null references public.profiles(id) on delete cascade,
  callee_id uuid not null references public.profiles(id) on delete cascade,
  call_type text not null check (call_type in ('audio', 'video')),
  status text not null default 'ringing' check (status in ('ringing', 'active', 'ended', 'missed', 'declined')),
  started_at timestamptz not null default now(),
  ended_at timestamptz
);

create index if not exists calls_participants_idx
  on public.calls (least(caller_id, callee_id), greatest(caller_id, callee_id), started_at desc);

create index if not exists calls_callee_ringing_idx
  on public.calls (callee_id, started_at desc)
  where status = 'ringing';

alter table public.calls enable row level security;

create policy "Call participants can view calls"
  on public.calls for select
  to authenticated
  using (auth.uid() = caller_id or auth.uid() = callee_id);

create policy "Accepted friends can start calls"
  on public.calls for insert
  to authenticated
  with check (
    auth.uid() = caller_id
    and public.are_friends(caller_id, callee_id)
  );

create policy "Call participants can update call status"
  on public.calls for update
  to authenticated
  using (auth.uid() = caller_id or auth.uid() = callee_id);

-- 5. STORAGE BUCKET (Private Chat Media: Photos & Voice Notes)
insert into storage.buckets (id, name, public)
values ('chat-media', 'chat-media', false)
on conflict (id) do nothing;

create policy "Authenticated users can upload chat media"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'chat-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Authenticated users can read chat media"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'chat-media');

-- 6. MESSAGE REACTIONS, SHARED CHAT SETTINGS & PERSONAL PREFERENCES
create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null,
  updated_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

create index if not exists message_reactions_message_idx
  on public.message_reactions (message_id);

alter table public.message_reactions enable row level security;

create policy "Participants can view message reactions"
  on public.message_reactions for select
  to authenticated
  using (
    exists (
      select 1 from public.messages m
      where m.id = message_id
        and (m.sender_id = auth.uid() or m.receiver_id = auth.uid())
    )
  );

create policy "Users can set their own reaction"
  on public.message_reactions for insert
  to authenticated
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.messages m
      where m.id = message_id
        and (m.sender_id = auth.uid() or m.receiver_id = auth.uid())
    )
  );

create policy "Users can update their own reaction"
  on public.message_reactions for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users can remove their own reaction"
  on public.message_reactions for delete
  to authenticated
  using (auth.uid() = user_id);

create table if not exists public.conversation_settings (
  pair_key text primary key,
  user_a uuid not null references public.profiles(id) on delete cascade,
  user_b uuid not null references public.profiles(id) on delete cascade,
  theme_color_value bigint not null default 4278226764,
  quick_emoji text not null default '👍',
  updated_at timestamptz not null default now()
);

alter table public.conversation_settings enable row level security;

create policy "Participants can view shared chat settings"
  on public.conversation_settings for select
  to authenticated
  using (auth.uid() = user_a or auth.uid() = user_b);

create policy "Participants can insert shared chat settings"
  on public.conversation_settings for insert
  to authenticated
  with check (auth.uid() = user_a or auth.uid() = user_b);

create policy "Participants can update shared chat settings"
  on public.conversation_settings for update
  to authenticated
  using (auth.uid() = user_a or auth.uid() = user_b)
  with check (auth.uid() = user_a or auth.uid() = user_b);

create table if not exists public.user_conversation_prefs (
  user_id uuid not null references public.profiles(id) on delete cascade,
  partner_id uuid not null references public.profiles(id) on delete cascade,
  nickname text,
  is_muted boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, partner_id)
);

alter table public.user_conversation_prefs enable row level security;

create policy "Users can manage their own conversation prefs"
  on public.user_conversation_prefs for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- 7. REALTIME PUBLICATION
alter publication supabase_realtime add table public.messages;
alter publication supabase_realtime add table public.calls;
alter publication supabase_realtime add table public.friendships;
alter publication supabase_realtime add table public.message_reactions;
alter publication supabase_realtime add table public.conversation_settings;
