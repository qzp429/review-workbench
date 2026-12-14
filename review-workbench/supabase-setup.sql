-- 需求变更评审工作台：项目表
create table if not exists projects (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text default 'CR',
  baseline text default '',
  stage text default 'S1',
  base_items int default 320,
  stages jsonb default '{}'::jsonb,
  created_at timestamptz default now()
);

-- 变更台账
create table if not exists change_requests (
  id uuid primary key default gen_random_uuid(),
  project_id uuid references projects(id) on delete cascade,
  code text not null,
  title text not null,
  grade text,
  type text,
  requester text,
  entry text,
  volume text,
  systems text,
  effort numeric default 0,
  status text,
  stage text,
  created date,
  target date,
  release text,
  basis text,
  bg_now text,
  bg_impact text,
  whitelist boolean default false,
  wl_cat text,
  emergency boolean default false,
  conclusion text,
  "condition" text,
  verifier text,
  decided_at date,
  retries int default 0,
  materials jsonb default '[]'::jsonb,
  history jsonb default '[]'::jsonb,
  created_at timestamptz default now()
);

-- 参数库（受理窗口 / 受理方式 / 决策时限 / 本期规则 / 所属分册模块）
create table if not exists param_options (
  key text not null,
  value text not null,
  sort int default 0,
  primary key (key, value)
);

-- 旧表升级：变更背景三字段 + 所属分册/模块（已建过表的执行这三行即可）
alter table change_requests add column if not exists bg_now text;
alter table change_requests add column if not exists bg_impact text;
alter table change_requests add column if not exists volume text;
alter table change_requests add column if not exists release text;

-- 访问策略：仅登录用户可读写（配合 Supabase Email 登录）
alter table projects enable row level security;
alter table change_requests enable row level security;
alter table param_options enable row level security;
drop policy if exists "anon all projects" on projects;
drop policy if exists "anon all change_requests" on change_requests;
drop policy if exists "anon all param_options" on param_options;
drop policy if exists "auth all projects" on projects;
drop policy if exists "auth all change_requests" on change_requests;
drop policy if exists "auth all param_options" on param_options;
create policy "auth all projects" on projects for all to authenticated using (true) with check (true);
create policy "auth all change_requests" on change_requests for all to authenticated using (true) with check (true);
create policy "auth all param_options" on param_options for all to authenticated using (true) with check (true);

-- 表级授权：登录用户（authenticated）可读写，匿名只读拒绝
grant usage on schema public to authenticated;
revoke all on table public.projects from anon;
revoke all on table public.change_requests from anon;
revoke all on table public.param_options from anon;
grant select, insert, update, delete on table public.projects to authenticated;
grant select, insert, update, delete on table public.change_requests to authenticated;
grant select, insert, update, delete on table public.param_options to authenticated;

-- ============ 角色权限：viewer 只读 / analyst 需求分析师 / manager 需求经理 / admin 管理员 ============
create table if not exists profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  role text not null default 'analyst' check (role in ('viewer','analyst','manager','admin')),
  created_at timestamptz default now()
);

-- 已有账号先补一行（默认 analyst 需求分析师）
insert into profiles (id, email)
select id, email from auth.users
on conflict (id) do nothing;

-- 新人注册自动建行
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer as $$
begin
  insert into public.profiles (id, email, role) values (new.id, new.email, 'analyst')
  on conflict (id) do nothing;
  return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- 策略：本人可看自己；经理/管理员可看全量 + 改任意人 role
alter table profiles enable row level security;

-- security definer 函数（解决 RLS 无限递归的关键）
drop function if exists public.is_manager();
create function public.is_manager()
returns boolean language sql stable
security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid()
      and p.role in ('manager','admin')
  );
$$;
grant execute on function public.is_manager() to authenticated;

drop policy if exists "profiles read own" on profiles;
create policy "profiles read own" on profiles for select to authenticated using (auth.uid() = id);

-- 经理/管理员 可看所有行（调用 is_manager() 避免 RLS 递归）
drop policy if exists "profiles manager sees all" on profiles;
create policy "profiles manager sees all" on profiles for select to authenticated using (public.is_manager());

-- 经理/管理员 可改任意行 role
drop policy if exists "profiles admin update role" on profiles;
create policy "profiles admin update role" on profiles for update to authenticated using (public.is_manager());

-- 本人可改自己的资料（email / role 兜底）
drop policy if exists "profiles self update" on profiles;
create policy "profiles self update" on profiles for update to authenticated using (auth.uid() = id);

grant select, update on table public.profiles to authenticated;

-- ============ 提交 / 审批留痕字段 ============
alter table change_requests add column if not exists submitter_id   uuid;
alter table change_requests add column if not exists submitter_name text;
alter table change_requests add column if not exists submitter_mail text;
alter table change_requests add column if not exists submitted_at   timestamptz;
alter table change_requests add column if not exists approver_name  text;
alter table change_requests add column if not exists approved_at    timestamptz;
alter table change_requests add column if not exists approval_note  text;

-- ============ 老角色迁移：editor → analyst，并指定需求经理 ============
alter table profiles drop constraint if exists profiles_role_check;
-- 先把历史取值归一（editor 及任何非法值 → analyst），数据干净后再加约束
update profiles set role = 'analyst'
  where role is null or role not in ('viewer','analyst','manager','admin');
-- 指定审批人（把邮箱换成真实的需求经理账号）
-- update profiles set role = 'manager' where email = 'manager@company.com';
alter table profiles add constraint profiles_role_check
  check (role in ('viewer','analyst','manager','admin'));
alter table profiles alter column role set default 'analyst';


-- ============================================================
-- 【增量升级 · 必执行】补齐本云端库缺失的列（全部幂等，可重复执行）
-- 现象：新增变更报 "Could not find the 'approval_note' column ... in the schema cache"
-- 原因：云端 change_requests 仍是旧表结构，缺以下列。执行一次即可。
-- 注意：PostgREST 有 schema 缓存，执行后如需立即生效，可在 SQL Editor 再执行：
--       notify pgrst, 'reload schema';
-- ============================================================
alter table change_requests add column if not exists bg_now         text;
alter table change_requests add column if not exists bg_impact      text;
alter table change_requests add column if not exists volume         text;
alter table change_requests add column if not exists release        text;
alter table change_requests add column if not exists submitter_id   uuid;
alter table change_requests add column if not exists submitter_name text;
alter table change_requests add column if not exists submitter_mail text;
alter table change_requests add column if not exists submitted_at   timestamptz;
alter table change_requests add column if not exists approver_name  text;
alter table change_requests add column if not exists approved_at    timestamptz;
alter table change_requests add column if not exists approval_note  text;
alter table change_requests add column if not exists assignee_id    uuid;
alter table change_requests add column if not exists assignee_name  text;
alter table change_requests add column if not exists assignee_mail  text;
notify pgrst, 'reload schema';

-- ============================================================
-- 【补充】分册映射表 baseline_entries
-- 代码 (TB_ENTRY) 读写此表，但页面内 SQL_TEXT 未包含其建表语句。
-- 若已在"分册映射"功能中使用云端同步，需执行以下语句。
-- ============================================================
create table if not exists baseline_entries (
  id uuid primary key default gen_random_uuid(),
  project_id uuid references projects(id) on delete cascade,
  volume text default '',
  code text default '',
  name text not null default '',
  note text default '',
  sort int default 0,
  created_at timestamptz default now()
);
alter table baseline_entries enable row level security;
drop policy if exists "auth all baseline_entries" on baseline_entries;
create policy "auth all baseline_entries" on baseline_entries
  for all to authenticated using (true) with check (true);
grant usage on schema public to authenticated;
revoke all on table public.baseline_entries from anon;
grant select, insert, update, delete on table public.baseline_entries to authenticated;
