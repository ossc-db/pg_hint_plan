-- Join hints with enable_material and enable_memoize

LOAD 'pg_hint_plan';
SET pg_hint_plan.debug_print TO on;
SET client_min_messages TO LOG;
SET max_parallel_workers_per_gather TO 0;

CREATE SCHEMA join_enable_gucs;
SET search_path TO join_enable_gucs;

CREATE TABLE t_outer (k int);
CREATE TABLE t_inner (k int PRIMARY KEY, v text);
INSERT INTO t_outer SELECT g % 50 FROM generate_series(1, 10000) g;
INSERT INTO t_inner SELECT g, 'x' FROM generate_series(0, 49) g;
-- Append cannot restore a scan position, so a merge join with bp as inner
-- side requires a Materialize.
CREATE TABLE a (k int, pad text);
CREATE INDEX ON a (k);
CREATE TABLE bp (k int, pad text) PARTITION BY RANGE (k);
CREATE TABLE bp1 PARTITION OF bp FOR VALUES FROM (0) TO (5);
CREATE TABLE bp2 PARTITION OF bp FOR VALUES FROM (5) TO (10);
CREATE INDEX ON bp (k);
INSERT INTO a SELECT g % 10, 'a' FROM generate_series(1, 3000) g;
INSERT INTO bp SELECT g % 10, 'b' FROM generate_series(1, 3000) g;
ANALYZE t_outer, t_inner, a, bp;

-- NestLoop and Materialize
/*+ Set(enable_material off) NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k <> t_inner.k;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k <> t_inner.k;

-- NestLoop and Memoize
SET enable_memoize TO off;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;
-- Memoize hint wins over enable_memoize
/*+ NestLoop(t_outer t_inner) Memoize(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;
RESET enable_memoize;
-- Memoize allowed, even if enable_nestloop is off
SET enable_nestloop TO off;
/*+ NestLoop(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;
RESET enable_nestloop;
-- Memoize hint allows Memoize, without forcing it
/*+ NestLoop(t_outer t_inner) Memoize(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k <> t_inner.k;
-- Memoize keeps the join order of Leading
/*+ Leading((t_inner t_outer)) NestLoop(t_outer t_inner) Memoize(t_outer t_inner) */
EXPLAIN (COSTS OFF) SELECT * FROM t_outer JOIN t_inner ON t_outer.k = t_inner.k;

-- MergeJoin and Materialize
SET enable_sort TO off;
SET enable_material TO off;
/*+ MergeJoin(a bp) */
EXPLAIN (COSTS OFF) SELECT count(*) FROM a JOIN bp ON a.k = bp.k;
-- Materialize required, so the join is disabled
/*+ MergeJoin(x y) */
EXPLAIN (COSTS OFF) SELECT count(*) FROM bp x JOIN bp y ON x.k = y.k;
RESET enable_material;
/*+ MergeJoin(a bp) */
EXPLAIN (COSTS OFF) SELECT count(*) FROM a JOIN bp ON a.k = bp.k;
RESET enable_sort;

DROP SCHEMA join_enable_gucs CASCADE;
