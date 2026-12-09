/*
Least-privilege access for a reporting database holding (synthetic) PHI.
  role_report_reader  read rpt views only (Power BI)
  role_analyst        read rpt, caboodle, clarity, dq; identifiers masked
  role_phi_reader     unmasked identifiers
  role_etl            run the load procedures
In a domain, each role would be granted to an Active Directory group. This lab host is not
domain-joined, so the demo uses users WITHOUT LOGIN, impersonated with EXECUTE AS USER.

Sources:
  https://learn.microsoft.com/en-us/sql/relational-databases/security/dynamic-data-masking?view=sql-server-ver17
  https://learn.microsoft.com/en-us/sql/relational-databases/security/row-level-security?view=sql-server-ver17
*/
USE JemHealth;
GO
-- Roles
CREATE ROLE role_report_reader;
CREATE ROLE role_analyst;
CREATE ROLE role_phi_reader;
CREATE ROLE role_etl;

GRANT SELECT ON SCHEMA::rpt TO role_report_reader;

GRANT SELECT ON SCHEMA::rpt      TO role_analyst;
GRANT SELECT ON SCHEMA::caboodle TO role_analyst;
GRANT SELECT ON SCHEMA::clarity  TO role_analyst;
GRANT SELECT ON SCHEMA::dq       TO role_analyst;

GRANT SELECT ON SCHEMA::clarity TO role_phi_reader;
GRANT UNMASK ON SCHEMA::clarity TO role_phi_reader;     -- granular UNMASK (SQL Server 2022+)

GRANT EXECUTE ON SCHEMA::etl TO role_etl;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::stg      TO role_etl;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::clarity  TO role_etl;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::caboodle TO role_etl;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dq       TO role_etl;
GO

-- Dynamic data masking on direct identifiers
ALTER TABLE clarity.patient ALTER COLUMN first_name ADD MASKED WITH (FUNCTION = 'partial(1, "xxxx", 0)');
ALTER TABLE clarity.patient ALTER COLUMN last_name  ADD MASKED WITH (FUNCTION = 'partial(1, "xxxx", 0)');
ALTER TABLE clarity.patient ALTER COLUMN mrn        ADD MASKED WITH (FUNCTION = 'default()');
ALTER TABLE clarity.patient ALTER COLUMN birth_date ADD MASKED WITH (FUNCTION = 'default()');
GO

-- Row-level security: clinic managers see only their clinic
CREATE TABLE sec.user_location (
    user_name   SYSNAME NOT NULL,
    location_id CHAR(3) NOT NULL,
    CONSTRAINT pk_user_location PRIMARY KEY (user_name, location_id)
);
GO
CREATE OR ALTER FUNCTION sec.fn_department_access (@department_key INT)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
    SELECT 1 AS allowed
    WHERE IS_MEMBER('db_owner') = 1
       OR IS_ROLEMEMBER('role_analyst') = 1
       OR IS_ROLEMEMBER('role_etl') = 1
       OR EXISTS (SELECT 1
                  FROM sec.user_location ul
                  JOIN caboodle.dim_department d ON d.location_id = ul.location_id
                  WHERE d.department_key = @department_key
                    AND ul.user_name = USER_NAME());
GO
CREATE SECURITY POLICY sec.policy_department_access
    ADD FILTER PREDICATE sec.fn_department_access(department_key) ON caboodle.fact_appointment
    WITH (STATE = ON);
GO

-- Demo users (no login; for testing with EXECUTE AS)
CREATE USER demo_report_reader  WITHOUT LOGIN;
CREATE USER demo_analyst        WITHOUT LOGIN;
CREATE USER demo_mgr_northgate  WITHOUT LOGIN;
CREATE USER demo_mgr_eastbrook  WITHOUT LOGIN;
CREATE USER demo_phi_auditor    WITHOUT LOGIN;

ALTER ROLE role_report_reader ADD MEMBER demo_report_reader;
ALTER ROLE role_analyst       ADD MEMBER demo_analyst;
ALTER ROLE role_report_reader ADD MEMBER demo_mgr_northgate;
ALTER ROLE role_report_reader ADD MEMBER demo_mgr_eastbrook;
ALTER ROLE role_phi_reader    ADD MEMBER demo_phi_auditor;

INSERT sec.user_location (user_name, location_id) VALUES
    ('demo_mgr_northgate', 'L02'),
    ('demo_mgr_eastbrook', 'L03');
GO
/* Note: demo_report_reader has no row in sec.user_location, so it sees no
   appointment rows at all. Report readers must be mapped to the locations
   they manage; access is denied by default. */
