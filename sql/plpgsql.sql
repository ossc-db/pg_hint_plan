--
-- Scenarios with various PL/pgsql functions
--

SET search_path TO public;
SET client_min_messages TO log;
\set SHOW_CONTEXT always

LOAD 'pg_hint_plan';
SET pg_hint_plan.debug_print TO on;
SET compute_query_id = on;
SHOW pg_hint_plan.enable_hint_table;

-- Internal handling of hints within plpgsql functions.
-- This forces an exception, manipulating internally plpgsql_recurse_level.
create or replace function test_hint_exception(level int)
returns void language plpgsql as $$
begin
  level := level + 1;
  raise notice 'Execution of test_hint_exception at level %', level;
  if level > 1 then
    -- This triggers the exception below, ending execution.
    execute 'select ''x''::numeric';
  end if;
  raise notice 'End of test_hint_exception at level %', level;
  execute 'select test_hint_exception(' || level || ')';
  exception when others then end;
$$;
-- Having a transaction context is essential to mess up with the
-- plpgsql_recurse_level.
begin;
select set_config('compute_query_id','off', true);
-- Show plan without hints
explain (costs false) with test as (select 'z' val)
  select t1.val from test t1, test t2 where t1.val = t2.val;
-- Invoke function that internally throws an exception with two
-- levels of nesting.
select test_hint_exception(0);
-- Show plan with hint, stored as an internal state of plpgsql_recurse_level.
explain (costs false) with test /*+ MergeJoin(t1 t2) */
  as (select 'x' val) select t1.val from test t1, test t2 where t1.val = t2.val;
-- This query should have the same plan as the first one, without hints.
explain (costs false) with test as (select 'y' val)
  select t1.val from test t1, test t2 where t1.val = t2.val;
-- Again, with one level of nesting.
select test_hint_exception(1);
-- Show plan with hint.
explain (costs false) with test /*+ MergeJoin(t1 t2) */
  as (select 'x' val) select t1.val from test t1, test t2 where t1.val = t2.val;
-- This query should have no hints.
explain (costs false) with test as (select 'y' val)
  select t1.val from test t1, test t2 where t1.val = t2.val;
rollback;
-- Still no hints used here.
explain (costs false) with test as (select 'y' val)
  select t1.val from test t1, test t2 where t1.val = t2.val;
drop function test_hint_exception;

-- Test hints with function using transactions internally.
create table test_hint_tab (a int);
-- Function called in a nested loop to check for hints.
create function test_hint_queries(run int, level int) returns void
language plpgsql as $$
declare c text;
begin
  level := level + 1;
  -- Stopping at two levels of nesting should be sufficient..
  if level > 2 then
    return;
  end if;
  -- Mix of queries with and without hints.  The level is mixed in the
  -- query string to show it in the output generated.
  raise notice 'Execution % at level %, hash-join t2/t1 hint', run, level;
  execute 'explain (costs false) with test /*+ HashJoin(t2 t1) */
    as (select ' || level || ' val)
    select t1.val from test t1, test t2 where t1.val = t2.val;'
    into c;
  raise notice 'Execution % at level %, no hints', run, level;
  execute 'explain (costs false) with test
    as (select ' || level || ' val)
    select t1.val from test t1, test t2 where t1.val = t2.val;'
    into c;
  raise notice 'Execution % at level %, merge-join t1/t2 hint', run, level;
  execute 'explain (costs false) with test /*+ MergeJoin(t1 t2) */
    as (select ' || level || ' val)
    select t1.val from test t1, test t2 where t1.val = t2.val;'
    into c;
  execute 'select test_hint_queries(' || run || ',' || level || ')';
end; $$;

-- Entry point of this test.  This executes the transaction
-- commands while calling test_hint_queries in a nested loop.
-- "mode" can be set to "before" or "after", to control the timing of
-- the subtransaction commands launched in this procedure.
create procedure test_hint_transaction(mode text)
language plpgsql as $$
declare c text;
begin
  for i in 0..3 loop

    if mode = 'before' then
      execute 'select test_hint_queries(' || i || ', 0)';
      insert into test_hint_tab (a) values (i);
    end if;

    -- Mix commits and rollbacks.
    if i % 2 = 0 then
      commit;
    else
      rollback;
    end if;

    if mode = 'after' then
      execute 'select test_hint_queries(' || i || ', 0)';
      insert into test_hint_tab (a) values (i);
    end if;
  end loop;
end; $$;

call test_hint_transaction('before');
call test_hint_transaction('after');

table test_hint_tab;
drop procedure test_hint_transaction;
drop function test_hint_queries;
drop table test_hint_tab;

-- A query keeps its hints if functions run other queries, or catch errors,
-- while it is planned.
create table test_hint_state (a int primary key);
create function test_hint_state_error(x int) returns int
language plpgsql immutable as $$
begin
  begin
    perform 1 / 0;
  exception when division_by_zero then
  end;
  return x;	-- not planned, unlike other expressions
end; $$;
create function test_hint_state_query() returns int
language plpgsql immutable as $$
begin
  execute 'select 1';
  return 1;
end; $$;
-- Shows the plan of a query without hints, planned while planning another.
create function test_hint_state_explain() returns void language plpgsql as $$
declare r text;
begin
  for r in execute 'explain (costs false)
    select * from test_hint_state t where a = test_hint_state_query()'
  loop
    raise notice '%', r;
  end loop;
end; $$;
create function test_hint_state_nested() returns int
language plpgsql immutable as $$
begin
  perform test_hint_state_explain();
  return 1;
end; $$;
set enable_bitmapscan to off;
/*+ SeqScan(t) */ explain (costs false)
  select * from test_hint_state t where a = test_hint_state_error(1);
/*+ SeqScan(t) */ explain (costs false)
  select * from test_hint_state t where a = test_hint_state_nested();
reset enable_bitmapscan;
drop function test_hint_state_nested;
drop function test_hint_state_explain;
drop function test_hint_state_query;
drop function test_hint_state_error;
drop table test_hint_state;

-- Queries in a function use only their own hints, whether or not query IDs
-- are computed.
create table test_hint_own (a int primary key);
-- Hinted and unhinted queries, one after the other.
create function test_hint_own_next() returns setof text language plpgsql as $$
begin
  for i in 1..2 loop
    return query execute
      'explain (costs false) select /*+ SeqScan(t) */ * from test_hint_own t where a = 1';
    return query execute
      'explain (costs false) select * from test_hint_own t where a = 1';
  end loop;
end; $$;
-- Unhinted query, called from a hinted one.
create function test_hint_own_nested() returns setof text language plpgsql as $$
begin
  return query execute
    'explain (costs false) select * from test_hint_own t where a = 1';
end; $$;
-- Hinted query failing, then an unhinted one.
create function test_hint_own_error() returns setof text language plpgsql as $$
begin
  begin
    execute 'select /*+ SeqScan(t) */ 1 / 0 from test_hint_own t';
  exception when division_by_zero then
  end;
  return query execute
    'explain (costs false) select * from test_hint_own t where a = 1';
end; $$;
set enable_bitmapscan to off;
set enable_seqscan to off;
set compute_query_id = off;
select * from test_hint_own_next();
/*+ SeqScan(t) */ select * from test_hint_own_nested();
select * from test_hint_own_error();
set compute_query_id = on;
select * from test_hint_own_next();
/*+ SeqScan(t) */ select * from test_hint_own_nested();
select * from test_hint_own_error();
reset enable_bitmapscan;
reset enable_seqscan;
drop function test_hint_own_next;
drop function test_hint_own_nested;
drop function test_hint_own_error;
drop table test_hint_own;
