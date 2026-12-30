-- ============================================================================
-- Talku Migration: Persisted Message Reactions & Conversation Settings
-- Run this once in Supabase -> SQL Editor -> New Query
-- ============================================================================

-- 1. MESSAGE REACTIONS (Synced live between both participants)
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

drop policy if exists "Participants can view message reactions" on public.message_reactions;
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

drop policy if exists "Users can set their own reaction" on public.message_reactions;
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

drop policy if exists "Users can update their own reaction" on public.message_reactions;
create policy "Users can update their own reaction"
  on public.message_reactions for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Users can remove their own reaction" on public.message_reactions;
create policy "Users can remove their own reaction"
  on public.message_reactions for delete
  to authenticated
  using (auth.uid() = user_id);

-- 2. SHARED CONVERSATION SETTINGS (Chat Theme Color & Quick Emoji)
create table if not exists public.conversation_settings (
  pair_key text primary key,
  user_a uuid not null references public.profiles(id) on delete cascade,
  user_b uuid not null references public.profiles(id) on delete cascade,
  theme_color_value bigint not null default 4278226764,
  quick_emoji text not null default '👍',
  updated_at timestamptz not null default now()
);

alter table public.conversation_settings enable row level security;

drop policy if exists "Participants can view shared chat settings" on public.conversation_settings;
create policy "Participants can view shared chat settings"
  on public.conversation_settings for select
  to authenticated
  using (auth.uid() = user_a or auth.uid() = user_b);

drop policy if exists "Participants can insert shared chat settings" on public.conversation_settings;
create policy "Participants can insert shared chat settings"
  on public.conversation_settings for insert
  to authenticated
  with check (auth.uid() = user_a or auth.uid() = user_b);

drop policy if exists "Participants can update shared chat settings" on public.conversation_settings;
create policy "Participants can update shared chat settings"
  on public.conversation_settings for update
  to authenticated
  using (auth.uid() = user_a or auth.uid() = user_b)
  with check (auth.uid() = user_a or auth.uid() = user_b);

-- 3. PERSONAL CONVERSATION PREFERENCES (Nickname & Mute per user)
create table if not exists public.user_conversation_prefs (
  user_id uuid not null references public.profiles(id) on delete cascade,
  partner_id uuid not null references public.profiles(id) on delete cascade,
  nickname text,
  is_muted boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, partner_id)
);

alter table public.user_conversation_prefs enable row level security;

drop policy if exists "Users can manage their own conversation prefs" on public.user_conversation_prefs;
create policy "Users can manage their own conversation prefs"
  on public.user_conversation_prefs for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- 4. ENABLE REALTIME FOR REACTIONS & SHARED CHAT SETTINGS
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'message_reactions'
  ) then
    alter publication supabase_realtime add table public.message_reactions;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'conversation_settings'
  ) then
    alter publication supabase_realtime add table public.conversation_settings;
  end if;
end $$;
