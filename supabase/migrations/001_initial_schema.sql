-- STUDY GROUP initial database schema (Supabase / PostgreSQL)
-- Run in Supabase SQL Editor or with `supabase db push`.
create extension if not exists pgcrypto;

create type public.goal_period as enum ('monthly','weekly','daily');
create type public.goal_status as enum ('pending','partially_completed','completed');
create type public.room_visibility as enum ('private','public');
create type public.room_member_status as enum ('pending','active','declined');
create type public.meeting_type as enum ('physical','virtual');
create type public.meeting_status as enum ('proposed','confirmed','cancelled');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  institution text,
  faculty text,
  department text,
  level text,
  avatar_url text,
  bio text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end; $$;
create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();

create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name) values (new.id, coalesce(new.raw_user_meta_data->>'full_name','')) on conflict (id) do nothing;
  return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create table public.accountability_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 2 and 60),
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.accountability_group_members (
  group_id uuid not null references public.accountability_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','member')),
  joined_at timestamptz not null default now(),
  primary key (group_id,user_id)
);
create index accountability_members_user_idx on public.accountability_group_members(user_id);

create table public.partnership_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (sender_id<>recipient_id),
  unique(sender_id,recipient_id)
);
create index partnership_requests_recipient_idx on public.partnership_requests(recipient_id,status);

create table public.study_rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 2 and 70),
  description text,
  visibility public.room_visibility not null default 'private',
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.study_room_members (
  room_id uuid not null references public.study_rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('organiser','member')),
  status public.room_member_status not null default 'active',
  joined_at timestamptz not null default now(),
  primary key (room_id,user_id)
);
create index study_room_members_user_idx on public.study_room_members(user_id);

create table public.study_room_invitations (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.study_rooms(id) on delete cascade,
  invited_by uuid not null references public.profiles(id) on delete cascade,
  invited_user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')) ,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  unique(room_id,invited_user_id)
);

create table public.goals (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  accountability_group_id uuid references public.accountability_groups(id) on delete set null,
  parent_goal_id uuid references public.goals(id) on delete cascade,
  period public.goal_period not null,
  title text not null check (char_length(trim(title)) between 2 and 180),
  description text,
  status public.goal_status not null default 'pending',
  progress_percent integer not null default 0 check (progress_percent between 0 and 100),
  due_date date,
  completed_at timestamptz,
  missed_reason text,
  edit_count integer not null default 0 check (edit_count between 0 and 2),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((period='monthly' and parent_goal_id is null) or period in ('weekly','daily'))
);
create index goals_owner_period_idx on public.goals(owner_id,period,due_date);
create index goals_parent_idx on public.goals(parent_goal_id);

create table public.goal_edit_history (
  id uuid primary key default gen_random_uuid(),
  goal_id uuid not null references public.goals(id) on delete cascade,
  edited_by uuid not null references public.profiles(id) on delete cascade,
  previous_title text not null,
  previous_description text,
  new_title text not null,
  new_description text,
  edit_number integer not null check (edit_number between 1 and 2),
  edited_at timestamptz not null default now()
);

create or replace function public.track_goal_edits() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.title is distinct from old.title or new.description is distinct from old.description then
    if old.edit_count >= 2 then raise exception 'A goal can only be edited twice.'; end if;
    new.edit_count := old.edit_count + 1;
    insert into public.goal_edit_history(goal_id,edited_by,previous_title,previous_description,new_title,new_description,edit_number)
    values(old.id,auth.uid(),old.title,old.description,new.title,new.description,new.edit_count);
  else
    new.edit_count := old.edit_count;
  end if;
  new.updated_at := now();
  return new;
end; $$;
create trigger goals_track_edits before update on public.goals for each row execute function public.track_goal_edits();

create or replace function public.refresh_goal_progress() returns trigger language plpgsql security definer set search_path=public as $$
declare p_id uuid; total_count integer; done_count integer;
begin
  p_id := coalesce(new.parent_goal_id,old.parent_goal_id);
  if p_id is not null then
    select count(*), count(*) filter (where status='completed') into total_count,done_count from public.goals where parent_goal_id=p_id;
    update public.goals set progress_percent=case when total_count=0 then 0 else round(done_count*100.0/total_count)::int end,
      status=case when total_count>0 and done_count=total_count then 'completed'::public.goal_status when done_count>0 then 'partially_completed'::public.goal_status else 'pending'::public.goal_status end,
      completed_at=case when total_count>0 and done_count=total_count then coalesce(completed_at,now()) else null end
    where id=p_id;
  end if;
  return coalesce(new,old);
end; $$;
create trigger goals_refresh_parent after insert or update of status or delete on public.goals for each row execute function public.refresh_goal_progress();

create table public.room_messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.study_rooms(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);
create index room_messages_room_created_idx on public.room_messages(room_id,created_at desc);

create table public.shared_resources (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.study_rooms(id) on delete cascade,
  shared_by uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  description text,
  resource_url text,
  storage_path text,
  created_at timestamptz not null default now(),
  check (resource_url is not null or storage_path is not null)
);

create table public.meeting_proposals (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.study_rooms(id) on delete cascade,
  proposed_by uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  meeting_type public.meeting_type not null,
  starts_at timestamptz not null,
  duration_minutes integer not null check (duration_minutes between 15 and 720),
  venue text,
  virtual_link text,
  agenda text,
  description text,
  status public.meeting_status not null default 'proposed',
  required_confirmations integer not null default 1,
  created_at timestamptz not null default now(),
  check ((meeting_type='physical' and venue is not null) or (meeting_type='virtual' and virtual_link is not null))
);
create table public.meeting_confirmations (
  meeting_id uuid not null references public.meeting_proposals(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  confirmed_at timestamptz not null default now(),
  primary key (meeting_id,user_id)
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  type text not null,
  title text not null,
  body text,
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_user_unread_idx on public.notifications(user_id,created_at desc) where read_at is null;

-- Group creation is transactional and serialised per user to enforce both limits under concurrency.
create or replace function public.create_accountability_group(p_name text, p_member_ids uuid[] default '{}') returns uuid
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); group_uuid uuid; member_id uuid; unique_ids uuid[];
begin
  if actor is null then raise exception 'Sign in required.'; end if;
  select array_agg(distinct member_id order by member_id) into unique_ids from unnest(coalesce(p_member_ids,'{}'::uuid[]) || actor) as supplied(member_id) where member_id is not null;
  if cardinality(unique_ids)>4 then raise exception 'An accountability group can have at most 4 members.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(member_id::text, 41)) from unnest(unique_ids) as members(member_id) order by member_id;
  foreach member_id in array unique_ids loop
    if member_id<>actor and not exists(select 1 from public.partnership_requests pr where pr.status='accepted' and ((pr.sender_id=actor and pr.recipient_id=member_id) or (pr.sender_id=member_id and pr.recipient_id=actor))) then
      raise exception 'You can only add students who have accepted a partnership request with you.';
    end if;
    if (select count(*) from public.accountability_group_members where user_id=member_id)>=2 then
      raise exception 'Every student can belong to a maximum of 2 accountability groups.';
    end if;
  end loop;
  insert into public.accountability_groups(name,created_by) values(trim(p_name),actor) returning id into group_uuid;
  insert into public.accountability_group_members(group_id,user_id,role) select group_uuid,x,case when x=actor then 'owner' else 'member' end from unnest(unique_ids) x;
  return group_uuid;
end; $$;

create or replace function public.create_study_room(p_name text,p_description text default null,p_visibility public.room_visibility default 'private') returns uuid
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); room_uuid uuid;
begin
  if actor is null then raise exception 'Sign in required.'; end if;
  insert into public.study_rooms(name,description,visibility,created_by) values(trim(p_name),p_description,p_visibility,actor) returning id into room_uuid;
  insert into public.study_room_members(room_id,user_id,role,status) values(room_uuid,actor,'organiser','active');
  return room_uuid;
end; $$;

create or replace function public.request_to_join_room(p_room_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); vis public.room_visibility;
begin
  if actor is null then raise exception 'Sign in required.'; end if;
  select visibility into vis from public.study_rooms where id=p_room_id;
  if vis is null then raise exception 'Study room not found.'; end if;
  if vis='private' then raise exception 'This room is private and requires an invitation.'; end if;
  insert into public.study_room_members(room_id,user_id,status) values(p_room_id,actor,'pending') on conflict(room_id,user_id) do update set status='pending';
end; $$;

create or replace function public.approve_room_member(p_room_id uuid,p_user_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); n integer;
begin
  if not exists(select 1 from public.study_room_members where room_id=p_room_id and user_id=actor and role='organiser' and status='active') then raise exception 'Only the organiser can approve requests.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_room_id::text,82));
  select count(*) into n from public.study_room_members where room_id=p_room_id and status='active';
  if n>=8 then raise exception 'A study room can have at most 8 active members.'; end if;
  update public.study_room_members set status='active' where room_id=p_room_id and user_id=p_user_id and status='pending';
end; $$;

create or replace function public.propose_room_meeting(p_room_id uuid,p_title text,p_type public.meeting_type,p_starts_at timestamptz,p_duration integer,p_venue text default null,p_link text default null,p_agenda text default null,p_description text default null) returns uuid
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); active_count integer; meeting_uuid uuid;
begin
  if not exists(select 1 from public.study_room_members where room_id=p_room_id and user_id=actor and status='active') then raise exception 'Active room membership required.'; end if;
  select count(*) into active_count from public.study_room_members where room_id=p_room_id and status='active';
  insert into public.meeting_proposals(room_id,proposed_by,title,meeting_type,starts_at,duration_minutes,venue,virtual_link,agenda,description,required_confirmations)
  values(p_room_id,actor,p_title,p_type,p_starts_at,p_duration,p_venue,p_link,p_agenda,p_description,ceil(active_count*0.8)::int) returning id into meeting_uuid;
  insert into public.meeting_confirmations(meeting_id,user_id) values(meeting_uuid,actor);
  update public.meeting_proposals set status='confirmed' where id=meeting_uuid and required_confirmations<=1;
  return meeting_uuid;
end; $$;

create or replace function public.confirm_room_meeting(p_meeting_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); rid uuid;
begin
  select room_id into rid from public.meeting_proposals where id=p_meeting_id and status='proposed';
  if rid is null then raise exception 'Meeting is not open for confirmation.'; end if;
  if not exists(select 1 from public.study_room_members where room_id=rid and user_id=actor and status='active') then raise exception 'Active room membership required.'; end if;
  insert into public.meeting_confirmations(meeting_id,user_id) values(p_meeting_id,actor) on conflict do nothing;
  update public.meeting_proposals mp set status='confirmed' where mp.id=p_meeting_id and
    (select count(*) from public.meeting_confirmations mc where mc.meeting_id=mp.id)>=mp.required_confirmations;
end; $$;

create or replace function public.send_partnership_request(p_recipient uuid) returns uuid
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); request_uuid uuid;
begin
  if actor is null then raise exception 'Sign in required.'; end if;
  if actor=p_recipient then raise exception 'You cannot send a partnership request to yourself.'; end if;
  if not exists(select 1 from public.profiles where id=p_recipient) then raise exception 'Student not found.'; end if;
  insert into public.partnership_requests(sender_id,recipient_id) values(actor,p_recipient)
  on conflict(sender_id,recipient_id) do update set status='pending',created_at=now(),responded_at=null returning id into request_uuid;
  return request_uuid;
end; $$;

create or replace function public.respond_to_partnership_request(p_request uuid,p_accept boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
  update public.partnership_requests set status=case when p_accept then 'accepted' else 'declined' end,responded_at=now()
  where id=p_request and recipient_id=auth.uid() and status='pending';
  if not found then raise exception 'Pending request not found.'; end if;
end; $$;

create or replace function public.invite_to_private_room(p_room uuid,p_invited_user uuid) returns uuid
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); invitation_uuid uuid; vis public.room_visibility;
begin
  if not exists(select 1 from public.study_room_members where room_id=p_room and user_id=actor and status='active' and role='organiser') then raise exception 'Only the organiser can invite students.'; end if;
  select visibility into vis from public.study_rooms where id=p_room;
  if vis<>'private' then raise exception 'Use public-room join requests for discoverable rooms.'; end if;
  insert into public.study_room_invitations(room_id,invited_by,invited_user_id) values(p_room,actor,p_invited_user)
  on conflict(room_id,invited_user_id) do update set status='pending',invited_by=actor,created_at=now(),responded_at=null returning id into invitation_uuid;
  return invitation_uuid;
end; $$;

create or replace function public.respond_to_room_invitation(p_invitation uuid,p_accept boolean) returns void
language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); rid uuid;
begin
  select room_id into rid from public.study_room_invitations where id=p_invitation and invited_user_id=actor and status='pending';
  if rid is null then raise exception 'Pending invitation not found.'; end if;
  if p_accept then
    perform pg_advisory_xact_lock(hashtextextended(rid::text,82));
    if (select count(*) from public.study_room_members where room_id=rid and status='active')>=8 then raise exception 'A study room can have at most 8 active members.'; end if;
    insert into public.study_room_members(room_id,user_id,status) values(rid,actor,'active') on conflict(room_id,user_id) do update set status='active';
  end if;
  update public.study_room_invitations set status=case when p_accept then 'accepted' else 'declined' end,responded_at=now() where id=p_invitation;
end; $$;

-- SECURITY DEFINER membership predicates avoid recursive RLS policy evaluation.
create or replace function public.is_accountability_group_member(p_group uuid,p_user uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public set row_security=off as $$
  select exists(select 1 from public.accountability_group_members where group_id=p_group and user_id=p_user);
$$;
create or replace function public.is_active_room_member(p_room uuid,p_user uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public set row_security=off as $$
  select exists(select 1 from public.study_room_members where room_id=p_room and user_id=p_user and status='active');
$$;

-- RLS
alter table public.profiles enable row level security;
alter table public.accountability_groups enable row level security;
alter table public.partnership_requests enable row level security;
alter table public.accountability_group_members enable row level security;
alter table public.study_rooms enable row level security;
alter table public.study_room_members enable row level security;
alter table public.study_room_invitations enable row level security;
alter table public.goals enable row level security;
alter table public.goal_edit_history enable row level security;
alter table public.room_messages enable row level security;
alter table public.shared_resources enable row level security;
alter table public.meeting_proposals enable row level security;
alter table public.meeting_confirmations enable row level security;
alter table public.notifications enable row level security;

create policy "Profiles are discoverable to signed-in students" on public.profiles for select to authenticated using (true);
create policy "Students update own profile" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid());
create policy "Students view their partnership requests" on public.partnership_requests for select to authenticated using (sender_id=auth.uid() or recipient_id=auth.uid());
create policy "Group members can view their groups" on public.accountability_groups for select to authenticated using (public.is_accountability_group_member(id));
create policy "Group membership visible to group members" on public.accountability_group_members for select to authenticated using (public.is_accountability_group_member(accountability_group_members.group_id));
create policy "Users view their room invitations" on public.study_room_invitations for select to authenticated using (invited_user_id=auth.uid() or invited_by=auth.uid());
create policy "Room visibility" on public.study_rooms for select to authenticated using (visibility='public' or public.is_active_room_member(id));
create policy "Room members visible to room members" on public.study_room_members for select to authenticated using (public.is_active_room_member(study_room_members.room_id));
create policy "Users view own goals and group partners view shared goals" on public.goals for select to authenticated using (owner_id=auth.uid() or (accountability_group_id is not null and public.is_accountability_group_member(accountability_group_id)));
create policy "Users create own goals" on public.goals for insert to authenticated with check (owner_id=auth.uid() and (accountability_group_id is null or public.is_accountability_group_member(accountability_group_id)));
create policy "Users update own goals" on public.goals for update to authenticated using (owner_id=auth.uid()) with check (owner_id=auth.uid() and (accountability_group_id is null or public.is_accountability_group_member(accountability_group_id)));
create policy "Partners view goal edit history" on public.goal_edit_history for select to authenticated using (exists(select 1 from public.goals g where g.id=goal_id and (g.owner_id=auth.uid() or public.is_accountability_group_member(g.accountability_group_id))));
create policy "Room members read messages" on public.room_messages for select to authenticated using (public.is_active_room_member(room_messages.room_id));
create policy "Room members send messages" on public.room_messages for insert to authenticated with check (sender_id=auth.uid() and public.is_active_room_member(room_messages.room_id));
create policy "Room members view resources" on public.shared_resources for select to authenticated using (public.is_active_room_member(shared_resources.room_id));
create policy "Room members share resources" on public.shared_resources for insert to authenticated with check (shared_by=auth.uid() and public.is_active_room_member(shared_resources.room_id));
create policy "Room members view meetings" on public.meeting_proposals for select to authenticated using (public.is_active_room_member(meeting_proposals.room_id));
create policy "Meeting confirmations visible to room members" on public.meeting_confirmations for select to authenticated using (exists(select 1 from public.meeting_proposals p where p.id=meeting_confirmations.meeting_id and public.is_active_room_member(p.room_id)));
create policy "Users view own notifications" on public.notifications for select to authenticated using (user_id=auth.uid());
create policy "Users mark own notifications read" on public.notifications for update to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());

-- Mutations with membership-limit enforcement happen through the SECURITY DEFINER RPCs above.
revoke all on function public.create_accountability_group(text,uuid[]) from public;
grant execute on function public.create_accountability_group(text,uuid[]) to authenticated;
revoke all on function public.create_study_room(text,text,public.room_visibility) from public;
grant execute on function public.create_study_room(text,text,public.room_visibility) to authenticated;
revoke all on function public.request_to_join_room(uuid) from public;
grant execute on function public.request_to_join_room(uuid) to authenticated;
revoke all on function public.approve_room_member(uuid,uuid) from public;
grant execute on function public.approve_room_member(uuid,uuid) to authenticated;
revoke all on function public.propose_room_meeting(uuid,text,public.meeting_type,timestamptz,integer,text,text,text,text) from public;
grant execute on function public.propose_room_meeting(uuid,text,public.meeting_type,timestamptz,integer,text,text,text,text) to authenticated;
revoke all on function public.confirm_room_meeting(uuid) from public;
grant execute on function public.confirm_room_meeting(uuid) to authenticated;

-- Enforce the monthly -> weekly -> daily hierarchy and completion timestamps.
create or replace function public.validate_goal_hierarchy() returns trigger language plpgsql security definer set search_path=public as $$
declare parent_period public.goal_period; parent_owner uuid;
begin
  if new.period='monthly' then
    if new.parent_goal_id is not null then raise exception 'Monthly goals cannot have a parent goal.'; end if;
  else
    if new.parent_goal_id is null then raise exception 'Weekly and daily goals must be linked to a parent goal.'; end if;
    select period,owner_id into parent_period,parent_owner from public.goals where id=new.parent_goal_id;
    if not found then raise exception 'Parent goal not found.'; end if;
    if new.period='weekly' and parent_period<>'monthly' then raise exception 'A weekly goal must belong to a monthly goal.'; end if;
    if new.period='daily' and parent_period<>'weekly' then raise exception 'A daily goal must belong to a weekly goal.'; end if;
    if parent_owner<>new.owner_id then raise exception 'Child goals must belong to the same student as their parent.'; end if;
  end if;
  if new.status='completed' then new.progress_percent:=100; new.completed_at:=coalesce(new.completed_at,now());
  elsif new.status='pending' then new.progress_percent:=0; new.completed_at:=null;
  else new.completed_at:=null; end if;
  return new;
end; $$;
create trigger goals_validate_hierarchy before insert or update on public.goals for each row execute function public.validate_goal_hierarchy();

revoke all on function public.send_partnership_request(uuid) from public;
grant execute on function public.send_partnership_request(uuid) to authenticated;
revoke all on function public.respond_to_partnership_request(uuid,boolean) from public;
grant execute on function public.respond_to_partnership_request(uuid,boolean) to authenticated;
revoke all on function public.invite_to_private_room(uuid,uuid) from public;
grant execute on function public.invite_to_private_room(uuid,uuid) to authenticated;
revoke all on function public.respond_to_room_invitation(uuid,boolean) from public;
grant execute on function public.respond_to_room_invitation(uuid,boolean) to authenticated;
