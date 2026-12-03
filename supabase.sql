-- Material Price Tracker – Supabase schema.
-- Run in: Supabase dashboard > SQL Editor > New query > paste this whole file > Run.
-- Safe to re-run, and it upgrades a database made with an earlier version of this file.

-- Categories, in display order.
create table if not exists public.categories (
  id        bigint generated always as identity primary key,
  name      text not null unique check (name <> '' and strpos(name, '|') = 0),
  position  int  not null default 0
);

-- One row per item. Base price/month are NULL for an item that has no base price yet.
create table if not exists public.items (
  id          bigint generated always as identity primary key,
  category    text    not null,
  item        text    not null,
  base_month  text    check (base_month ~ '^\d{4}-(0[1-9]|1[0-2])$'),   -- "YYYY-MM"
  base_price  numeric check (base_price > 0),
  custom      boolean not null default false,                          -- kept for older app versions
  unique (category, item)
);

-- One row per item per month (a new price from that month on).
create table if not exists public.prices (
  id        bigint generated always as identity primary key,
  category  text    not null,
  item      text    not null,
  month     text    not null check (month ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  price     numeric not null check (price > 0),
  unique (category, item, month),
  foreign key (category, item) references public.items (category, item)
    on update cascade on delete cascade
);

-- First run only (no categories yet): start with the default categories and items.
do $$
begin
  if not exists (select 1 from public.categories) then
    insert into public.categories (name, position)
    values ('Meat', 1), ('Ingredient', 2), ('Expendables', 3), ('Others', 4)
    on conflict (name) do nothing;

    insert into public.items (category, item)
    select c, i from (values
      ('Meat','Boneless Chicken'), ('Meat','Boneless Skinless Chicken'), ('Meat','Pork Leg'), ('Meat','Pork Fat'),
      ('Meat','Mutton Leg'), ('Meat','Beef Knuckle'), ('Meat','Chicken Wings'),
      ('Ingredient','Vegetable Oil'), ('Ingredient','Sugar'), ('Ingredient','Salt (25kg)'), ('Ingredient','Mala Paste'),
      ('Ingredient','BBQ Sauce'),
      ('Expendables','PE Bags'), ('Expendables','HD Bags'), ('Expendables','Pull Towels'), ('Expendables','Blue Gloves'),
      ('Expendables','White Gloves'), ('Expendables','Garbage Bags'), ('Expendables','Apron'), ('Expendables','Hair Net')
    ) as v(c, i)
    on conflict (category, item) do nothing;
  end if;
end $$;

-- Upgrade: any category already used by an item must exist in categories.
insert into public.categories (name, position)
select distinct category, 100 from public.items
on conflict (name) do nothing;

-- Items belong to a category. Renaming a category renames it on its items and prices;
-- deleting a category deletes its items and their prices.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'items_category_fkey') then
    alter table public.items add constraint items_category_fkey
      foreign key (category) references public.categories (name) on update cascade on delete cascade;
  end if;
end $$;

-- Row Level Security: only signed-in users may touch the data.
alter table public.categories enable row level security;
alter table public.items      enable row level security;
alter table public.prices     enable row level security;

drop policy if exists "signed-in users manage categories" on public.categories;
drop policy if exists "signed-in users manage items"      on public.items;
drop policy if exists "signed-in users manage prices"     on public.prices;
create policy "signed-in users manage categories" on public.categories for all to authenticated using (true) with check (true);
create policy "signed-in users manage items"      on public.items      for all to authenticated using (true) with check (true);
create policy "signed-in users manage prices"     on public.prices     for all to authenticated using (true) with check (true);

-- Let the signed-in API role use the tables (no access for the anonymous role).
grant select, insert, update, delete on public.categories, public.items, public.prices to authenticated;
grant usage, select on all sequences in schema public to authenticated;
