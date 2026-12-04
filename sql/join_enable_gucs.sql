-- Tests for join hints with enable_material and enable_memoize

LOAD 'pg_hint_plan';
SET pg_hint_plan.debug_print TO on;
SET client_min_messages TO LOG;
SET max_parallel_workers_per_gather TO 0;

CREATE SCHEMA join_enable_gucs;
SET search_path TO join_enable_gucs;

-- Non-equijoin pair: a nested loop rescans its inner side for every outer
-- row, so the planner adds a Materialize on it when enable_material allows.
CREATE TABLE m1 (c1 int);
CREATE TABLE m2 (c1 int);
INSERT INTO m1 SELECT generate_series(1, 100);
INSERT INTO m2 SELECT generate_series(1, 100);

-- Outer side with many repeated keys and a small indexed inner side: a
-- parameterized nested loop is worth caching, so the planner adds a Memoize
-- when enable_memoize allows.
CREATE TABLE t_outer (k int);
CREATE TABLE t_inner (k int PRIMARY KEY, v text);
INSERT INTO t_outer SELECT g % 50 FROM generate_series(1, 10000) g;
INSERT INTO t_inner SELECT g, 'x' FROM generate_series(0, 49) g;

-- Plain table joined to a partitioned table: the partitions are read
-- through an Append, which cannot restore a scan position, so a merge join
-- with the partitioned table on the inner side needs a Materialize.
CREATE TABLE a (k int, pad text);
CREATE INDEX ON a (k);
CREATE TABLE bp (k int, pad text) PARTITION BY RANGE (k);
CREATE TABLE bp1 PARTITION OF bp FOR VALUES FROM (0) TO (5);
CREATE TABLE bp2 PARTITION OF bp FOR VALUES FROM (5) TO (10);
CREATE INDEX ON bp (k);
INSERT INTO a SELECT g % 10, 'a' FROM generate_series(1, 3000) g;
INSERT INTO bp SELECT g % 10, 'b' FROM generate_series(1, 3000) g;

ANALYZE m1, m2, t_outer, t_inner, a, bp;

--
-- NestLoop and Materialize
--

-- enable_material = off: no Materialize
SET enable_material TO off;
/*+ NestLoop(m1 m2) */
EXPLAIN (COSTS OFF) SELECT * FROM m1 JOIN m2 ON m1.c1 < m2.c1;

-- A negative hint goes through the same code: no Materialize
/*+ NoHashJoin(m1 m2) */
EXPLAIN (COSTS OFF) SELECT * FROM m1 JOIN m2 ON m1.c1 < m2.c1;

-- So does a Leading hint: no Materialize
/*+ Leading((m1 m2)) */
EXPLAIN (COSTS OFF) SELECT * FROM m1 JOIN m2 ON m1.c1 < m2.c1;
RESET enable_material;

-- enable_material = on: Materialize is still allowed
/*+ NestLoop(m1 m2) */
EXPLAIN (COSTS OFF) SELECT * FROM m1 JOIN m2 ON m1.c1 < m2.c1;

--
-- NestLoop and Memoize
--

-- Leave only a nested loop with or without Memoize
SET enable_hashjoin TO off;
SET enable_mergejoin TO off;
SET enable_material TO off;

-- enable_memoize = off: no Memoize
SET enable_memoize TO off;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;

-- A Memoize hint still gives a Memoize
/*+ Memoize(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;

-- enable_memoize = on: Memoize is still allowed
SET enable_memoize TO on;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;

RESET enable_hashjoin;
RESET enable_mergejoin;
RESET enable_material;
RESET enable_memoize;

--
-- MergeJoin and Materialize
--

-- enable_sort = off keeps the presorted index scans.
SET enable_hashjoin TO off;
SET enable_nestloop TO off;
SET enable_sort TO off;

-- enable_material = off: no Materialize
SET enable_material TO off;
/*+ MergeJoin(a bp) */
EXPLAIN (COSTS OFF) SELECT count(*) FROM a JOIN bp ON a.k = bp.k;

-- enable_material = on: Materialize is still allowed
SET enable_material TO on;
/*+ MergeJoin(a bp) */
EXPLAIN (COSTS OFF) SELECT count(*) FROM a JOIN bp ON a.k = bp.k;

RESET enable_hashjoin;
RESET enable_nestloop;
RESET enable_sort;
RESET enable_material;

--
-- A NestLoop hint with enable_nestloop = off
--

-- The hint still gives a nested loop, and Memoize is still allowed because
-- enable_memoize is on
SET enable_nestloop TO off;
SET enable_hashjoin TO off;
SET enable_mergejoin TO off;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;
RESET enable_nestloop;
RESET enable_hashjoin;
RESET enable_mergejoin;

-- Cleanup
DROP SCHEMA join_enable_gucs CASCADE;
