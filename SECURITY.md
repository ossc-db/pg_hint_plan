# Security Policy

## Supported Versions

pg_hint_plan maintains one stable branch per major version of PostgreSQL, in
line with the versions still supported by upstream (5 years).

Branches older than what PostgreSQL supports are not maintained.

As branches are maintained in parallel, a fix is released under a different
version number on each branch.  Advisories should list affected versions for
each branch, not as a single range.

## Reporting a Vulnerability

Please do not report suspected vulnerabilities in public issues or pull
requests.  Use GitHub's
[private vulnerability reporting](https://github.com/ossc-db/pg_hint_plan/security/advisories/new)
instead, including:

- The versions of PostgreSQL and pg_hint_plan.
- The relevant configuration, and the privileges required.
- A self-contained SQL script reproducing the problem.
- The security impact, including what an attacker gains that their existing
  privileges do not already allow.

Please contact the maintainers before requesting a CVE ID, so that the issue
and its affected versions can be confirmed first.  The maintainers will
request a CVE, if necessary, by themselves through the PostgreSQL CNA.

Vulnerabilities in PostgreSQL itself should be reported to the
[PostgreSQL Security Team](https://www.postgresql.org/support/security/).

## What Is Considered a Vulnerability

Example of issues treated as vulnerabilities, though this module:

- Memory corruption or stack manipulation
- Disclosure of server memory that a role should not have access to.

## What Is Not Considered a Vulnerability

pg_hint_plan follows the
[policy of the PostgreSQL project](https://www.postgresql.org/support/security/),
which typically does not consider a denial-of-service from an authenticated,
valid SQL statement to be a security vulnerability.

The following are therefore generally handled as regular bugs:

- Crashes, stack exhaustion, or excessive CPU or memory use caused by hints in
  a query submitted by an authenticated user, without any further impact such
  as those listed above.
- Inefficient query plans caused by hints.
- Issues that require superuser privileges.
- Issues that require write access to `hint_plan.hints`, when limited to a
  denial-of-service or to a change of query plans.  By default, `PUBLIC` is
  only granted `SELECT` on this table.

These bugs are still worth fixing.  Please report them as
[public issues](https://github.com/ossc-db/pg_hint_plan/issues).  If in doubt,
report the problem privately.
