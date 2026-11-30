# Mamori training lab: WSL Ubuntu, install, and access requests

Work through the sections in order. Each section ends with what you should see before you continue.

## Introduction

1. Set up the Windows Linux subsystem with Ubuntu Server.
2. Install Mamori Server.
3. Basic configuration:
   1. Server settings.
   2. SMTP server.
   3. LDAP provider.
   4. Add a local Mamori admin user account.
4. Create a Mamori SSH key.
5. Put the public key on the host of the Mamori server.
6. Create a Mamori SSH login to the Mamori server via localhost.
7. Assign grants for the Mamori SSH login to the local Mamori admin.
8. Create a data source and add the credential to the default database credential role.
9. Assign the database credential role and the database read-only role to the admin user.
10. Test Web SQL.
11. Create a non-admin user. Grant the policy user role to them. Grant the policy manager role to the admin user.
12. Create a requestable for the SSH login and the datasource.
13. Log in as the non-admin user and request access to the SSH login and the database.
14. Verify access via Web SQL and the portal.
15. Verify the database connection via Management Studio.

## Prerequisites

### System Requirements

- Windows 10 or Windows 11, 64-bit, with virtualization enabled in the firmware.
- About 8 GB of RAM. Mamori runs comfortably with 8 GB. The installer's minimum is 2 GB.
- At least 50 GB free disk. The installer warns below 50 GB and fails below 10 GB on the Ubuntu root filesystem.
- A browser on Windows. The portal is `https://localhost/`.

### Required Software and Access

- A Docker Hub login that can pull `iomamori/mamori-all-in-one`.
- A Mamori license file, if your build asks for one before the menus in this lab appear.
- An SMTP server you can send a test message through.
- An LDAP or Active Directory server reachable from Ubuntu, plus a bind account.
- A Microsoft SQL Server that Ubuntu can reach, with a SQL login you can store in Mamori.
- SQL Server Management Studio on Windows, and `sqlcmd` (installed with SSMS, or the standalone [go-sqlcmd](https://learn.microsoft.com/sql/tools/sqlcmd/sqlcmd-utility)).

Use these names so later steps match. Substitute your own SMTP, LDAP, and SQL Server values where a step says to.

| Item | Value |
| --- | --- |
| Ubuntu login on the Mamori host | your WSL user (example: `student`) |
| Portal bootstrap account | `root` plus the password you set at install |
| Local Mamori administrator | `labadmin` |
| Standard Mamori user | `labuser` |
| Mamori SSH key | `mamori_host` |
| SSH login | `mamori_localhost` |
| SQL Server datasource | `lab_sql` |
| Credential role | `default_database_credentials` |
| Read-only database role | `default_database_access_ro` |
| Role that can request access | `default_policy_user` |
| Role that approves requests (policy manager) | `default_policy_endorser` |

`default_policy_endorser` is the built-in policy manager role. Grant it to the administrator who approves requests.

| Policy | Use |
| --- | --- |
| `default_resource_policy` | SSH login, for a number of minutes (default 10) |
| `default_db_resource_policy` | Datasource credential plus Web SQL, for a number of minutes (default 10) |

These policies leave the grant pending after approval. The requester clicks **Execute** to start the timer.

## Installing the Linux Subsystem with Docker

The Ubuntu app for WSL is an Ubuntu Server userspace. It has no desktop. You administer Mamori from a browser on Windows.

### Enable Windows Subsystem for Linux (WSL)

Open **PowerShell as Administrator**:

```powershell
wsl --install --no-distribution
```

Restart Windows if the installer asks you to. Then confirm WSL is present:

```powershell
wsl --status
```

You should see a default version of 2.

### Install Ubuntu Server

Still in Administrator PowerShell:

```powershell
wsl --install -d Ubuntu-24.04
```

Launch **Ubuntu 24.04** from the Start menu and create the Linux user and password. That user is the host account for the SSH login later in this guide.

Confirm the distro:

```powershell
wsl -l -v
```

The version column for Ubuntu-24.04 should be `2`.

### Configure Ubuntu Environment

Docker on Ubuntu expects systemd. Inside the Ubuntu shell:

```bash
sudo tee /etc/wsl.conf >/dev/null <<'EOF'
[boot]
systemd=true
EOF
```

Back in Windows PowerShell, shut WSL down, then open Ubuntu again:

```powershell
wsl --shutdown
```

Inside Ubuntu, confirm systemd is pid 1 and install OpenSSH. Mamori will SSH to this same host on `localhost`.

```bash
ps -p 1 -o comm=
sudo apt-get update
sudo apt-get install -y ca-certificates curl gnupg openssh-server
sudo systemctl enable --now ssh
sudo systemctl status ssh --no-pager
```

`ps` should print `systemd`. `sshd` should be active and listening on port 22.

### Install Docker Engine

Install Docker Engine inside Ubuntu. The Mamori pre-check rejects the Snap Docker package, so use the Docker apt repository.

```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io
sudo systemctl enable --now docker
```

### Verify Docker Installation

```bash
sudo docker version
sudo docker run --rm hello-world
```

**Check:** `hello-world` prints a success message, and the server version is 26 or newer.

## Installing Mamori Server

### Download Installation Scripts

```bash
sudo apt-get install -y git
git clone https://github.com/mamori-io/mamori-server-scripts.git
cd mamori-server-scripts/media
```

### Run Validation Checks

Set the timezone to yours. The example uses Melbourne.

```bash
bash validate-install.sh --list-timezones Australia
bash validate-install.sh --set-timezone Australia/Melbourne --add-swap
bash validate-install.sh
```

Fix anything the script marks as a failure. `--add-swap` clears a missing-swap warning. The script also tells you whether the install will prompt for the portal `root` password.

### Install Mamori Server Container

```bash
bash install-dockehub.sh
```

When prompted, set a strong portal `root` password. The script pulls `iomamori/mamori-all-in-one:latest`, creates a container named `mamori` on the host network, starts it, and removes the password from the container environment after the first boot.

### Verify Installation

```bash
sudo docker ps --filter name=mamori
sudo docker logs -f mamori
```

Leave the logs with Ctrl-C once the stack is quiet and the container is still running. `docker ps` should show `mamori` with status Up.

### Access the Web Interface

On Windows, browse to:

`https://localhost/`

Accept the browser warning for the default certificate. Sign in as `root` with the password from the install prompt. Accept the license agreement if the portal shows it. If a license page is shown, upload the license file you were given and sign in again.

**Check:** the left navigation shows **Users**, **Roles**, **Datasources**, **SSH Logins**, and **Server Settings**.

## Configuring Mamori Server

Stay signed in as `root` for this section.

### Initial Server Configuration

Open **Server Settings → Properties**.

On the **General** tab:

1. Set **Public IP Address or Name** to `localhost` and click **Update**.
2. Set **Web Server URL** to `https://localhost/` and click **Update**.

On the **Service Ports** tab, confirm the web port is **443**.

**Check:** Properties shows `localhost` and `https://localhost/`.

### Configure SMTP Email Settings

Open **Server Settings → SMTP Settings**.

| Field | Lab value |
| --- | --- |
| Mamori Server URL | `https://localhost/` |
| Email From Address | an address your SMTP server will accept |
| Email Server Hostname | your SMTP host |
| Port | `587`, or the port your server uses |
| Use SSL | on if the server requires TLS |
| User Name / Password | the SMTP account, if authentication is required |

Click **Update SMTP Server Settings**. Click **Send Test Email** and confirm the message arrives.

Account-activation mail in the next steps uses this URL. If the test message fails, fix SMTP before you create users. You can still finish the lab by copying the activation link from the user screen.

### Configure LDAP Authentication

Open **Server Settings → Authentication Providers**. Add a provider of type LDAP.

| Field | What to enter |
| --- | --- |
| Name | a short name, for example `lab_ldap` |
| LDAP / Active Directory Server | hostname, or `ldaps://host:636` for LDAP over TLS |
| LDAP User (Bind DN) | the bind account, for example `cn=mamori,ou=services,dc=example,dc=com` |
| Password | the bind password |
| Base DN (optional) | `dc=example,dc=com` |

Click **Browse Directory**. Pick the organizational unit that contains the accounts Mamori should see. Leave the search filter empty unless your directory needs a custom filter. Leave **Supplemental Multi-Factor Provider** empty for this lab. Save the provider.

**Check:** Browse Directory shows your directory tree, and the provider is listed under Authentication Providers. `labadmin` and `labuser` in this guide are local Mamori users. The LDAP provider is here so the directory is connected. You do not need to sign in with an LDAP account to finish the lab.

### Create Local Administrator Account

Open **Users** and add a user.

| Field | Value |
| --- | --- |
| User ID | `labadmin` |
| Email Address | an address that can receive the SMTP test mail |
| User Name or Description | `Lab Administrator` |
| New User Profile | **Administrator - can make changes to any part of Mamori** |

Save. The administrator profile grants the built-in role `mamori_admin`.

On the saved user, click **Notify User** if SMTP is working. Otherwise click **Link** and open that URL in a private browser window. Set a password for `labadmin`.

Sign out of `root`. Sign in as `labadmin`. Use `labadmin` for the rest of the configuration.

**Check:** `labadmin` can open **Users** and **Server Settings**.

## Creating an SSH Login

### Generate SSH Key Pair

Open **Server Settings → Keys & Certificates**. Click add.

| Field | Value |
| --- | --- |
| Key Name | `mamori_host` |
| Type | `SSH` |
| Method | **Automatically - have mamori create a public and private pair.** |
| Algorithm | `ED25519` |

Click **Create Pair**.

On the `mamori_host` row, open the row menu and choose **Copy public key**. Paste it into a text file. It is a single line that starts with `ssh-ed25519`.

**Check:** `mamori_host` is listed with type SSH, and the copied text is one public-key line.

### Configure Host SSH Access

The SSH login connects to `127.0.0.1` port 22. With the all-in-one container on the host network, that is the Ubuntu SSH server from the WSL section.

In the Ubuntu shell, as the Linux user you will name on the SSH login:

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
cat >> ~/.ssh/authorized_keys <<'EOF'
ssh-ed25519 AAAA...paste-the-mamori_host-public-key...
EOF
chmod 600 ~/.ssh/authorized_keys
```

Replace the placeholder line with the exact public key you copied.

Confirm the key is one line and that `sshd` is still running:

```bash
wc -l ~/.ssh/authorized_keys
sudo systemctl status ssh --no-pager
```

**Check:** `authorized_keys` contains the `mamori_host` public key, and `ssh` is active.

### Create SSH Login in Mamori

In the portal, as `labadmin`, open **SSH Logins**. Click add.

| Field | Value |
| --- | --- |
| SSH Connection Name | `mamori_localhost` |
| Remote Host | `127.0.0.1` |
| TCP Port | `22` |
| Remote Server Authentication Method | **Public Key Authentication** |
| Remote User Name | your Ubuntu username, for example `student` |
| Private Key | `mamori_host` |
| Idle time-out (minutes) | `30` |

Save.

**Check:** the SSH Logins grid shows `mamori_localhost` with remote login `student@127.0.0.1` (your user) and private key `mamori_host`.

### Grant SSH Access to Administrator

On the `mamori_localhost` row, open the row menu and choose **Manage User Access**. Grant the login to `labadmin`.

`labadmin` already has `mamori_admin`, which includes the SSH privilege. The user grant is what places this login on `labadmin`'s SSH list.

### Test SSH Connection

Open **SSH Logins** again. The row should show a green connect (monitor) button. Click it.

A terminal session opens in the portal and you get a shell on the Ubuntu host.

**Check:** the shell prompt is your Ubuntu user on this machine. `hostname` matches the Ubuntu hostname. Close the session.

## Configuring Database Access

### Create Database Datasource

Open **Datasources** and add a datasource.

| Field | Value |
| --- | --- |
| Datasource Name | `lab_sql` |
| Datasource Type | Microsoft SQL Server |
| JDBC Driver | the SQL Server driver offered for that type |
| Datasource Hostname or IP address | the SQL Server host reachable from Ubuntu |
| Port | `1433`, or your SQL Server port |
| Default database | a database the SQL login can use, for example `labdb` |
| User Name | the SQL login |
| Password | the SQL login password |

Leave **Reset Password Every X Days** empty so Mamori keeps the password you typed. Save and validate the connection if the dialog offers validation.

The user and password on this form are stored as a datasource credential.

### Configure Database Credentials

Open **Roles**. On the `default_database_credentials` row, click the database-credentials action (**Set Datasource Credentials**).

Click **Add Credentials**.

| Field | Value |
| --- | --- |
| Datasource | `lab_sql` |
| Access mode | **Direct – use existing credential** |
| Existing credential | the SQL login you entered on `lab_sql` |

Continue and add the grant. Leave the validity open-ended for the lab.

**Check:** `default_database_credentials` lists the `lab_sql` credential.

### Assign Database Roles

Open **Users**, then `labadmin`. On the **Roles** section, grant:

- `default_database_credentials`
- `default_database_access_ro`

`default_database_credentials` carries the SQL login. `default_database_access_ro` carries Web SQL Editor, masked passthrough, and read privileges (`SELECT`, `CALL`, `EXECUTE SQL BLOCK`, `EXECUTE DYNAMIC SQL`).

Sign out and sign back in as `labadmin` so the new roles are on the session.

**Check:** **Users → labadmin → Roles** shows both roles in addition to `mamori_admin`.

### Test Database Connection with WebSQL

Open **Web SQL**. Choose datasource `lab_sql`. Run:

```sql
SELECT @@SERVERNAME AS server_name, DB_NAME() AS database_name, SUSER_SNAME() AS login_name;
```

**Check:** the grid returns one row. `database_name` is the default database from the datasource, and `login_name` is the SQL login stored on `lab_sql`. That is the target login Mamori used.

## On-Demand Access

### Create Standard User Account

As `labadmin`, open **Users** and add a user.

| Field | Value |
| --- | --- |
| User ID | `labuser` |
| Email Address | an address you can read, or any address if you will use the activation link |
| User Name or Description | `Lab User` |
| New User Profile | **I'll manually configure the user's Roles and Privileges later** |

Save. Notify the user, or copy the activation **Link**, and set a password for `labuser`.

Open `labuser` and grant the role `default_policy_user`.

That role has the **REQUEST** permission. It lets `labuser` open **Access Requests** and submit a request. Leave `mamori_admin`, `default_database_credentials`, and `default_database_access_ro` off `labuser`.

Open `labadmin` and grant the role `default_policy_endorser`.

That role is the policy manager. Members approve or deny requests under **Access Requests → Approve Request**.

**Check:** `labuser` has `default_policy_user` only. `labadmin` has `mamori_admin`, `default_database_credentials`, `default_database_access_ro`, and `default_policy_endorser`.

### Configure Request Policies

Still as `labadmin`. This step publishes the SSH login and the datasource with the built-in request policies. It does not grant standing access.

Open **SSH Logins**. On `mamori_localhost`, choose **Manage Request Grants**. Create a request grant:

| Field | Value |
| --- | --- |
| Grantee Type | User |
| User | `labuser` |
| Mamori Resource Policy | `default_resource_policy` |
| Permission(s) | `SSH` |
| Description | `Lab SSH access to the Mamori host` |

Save.

Open **Datasources**. On `lab_sql`, choose **Manage Request Grants**. Create a request grant:

| Field | Value |
| --- | --- |
| Grantee Type | User |
| User | `labuser` |
| Mamori Resource Policy | `default_db_resource_policy` |
| Credential | the SQL login on `lab_sql` |
| Description | `Lab SQL access` |

Save.

**Check:** each resource's request-grant list shows `labuser`, the policy above, and the SSH permission or the SQL credential.

### Request SSH Access

Use two browser sessions. A private window for one of the users keeps the cookies apart.

Sign in as `labuser`.

Open **Access Requests → Request A Resource**. Request `mamori_localhost`.

| Field | Value |
| --- | --- |
| Request | the `labuser` grant that uses `default_resource_policy` |
| time | `30` |

Submit the request.

**Check:** **Access Requests → Requests** shows the SSH request waiting for approval.

### Request Database Access

Still as `labuser`, open **Access Requests → Request A Resource**. Request `lab_sql`.

| Field | Value |
| --- | --- |
| Request | the `labuser` grant that uses `default_db_resource_policy` |
| time | `30` |

Use 30 minutes so you have time for Management Studio and `sqlcmd`. Submit the request.

**Check:** **Access Requests → Requests** shows the SSH request and the database request waiting for approval.

### Approve Access Requests

Sign in as `labadmin`.

Open **Access Requests → Approve Request**. Endorse both requests. Enter a short reason, for example `lab approval`.

Sign in again as `labuser`.

Open **Access Requests → Requests**. Each approved request has an **Execute** action, because these policies wait for the user to start the clock. Execute both.

**Check:** both requests show as active, with time remaining.

### Verify On-Demand Access

Stay signed in as `labuser` while the grants are active. If a screen does not show the resource, sign out and sign back in once.

Open **SSH Logins**. On `mamori_localhost`, click the green connect button.

**Check:** a shell opens as the Ubuntu user from the SSH login. Run `whoami` and `hostname`.

Open **Web SQL**, choose `lab_sql`, and run:

```sql
SELECT @@SERVERNAME AS server_name, DB_NAME() AS database_name, SUSER_SNAME() AS login_name;
```

**Check:** one row returns. `login_name` is the SQL credential on the request grant. `labuser` never typed that SQL password.

When the minutes expire, the connect button and Web SQL access for `labuser` stop until a new request is approved and executed.

## Database Access with SSMS and SQLCMD

Do this from Windows while the `labuser` database grant is still active.

### Configure SQL Server Proxy

In the portal, as `labadmin`, open **Server Settings → Proxies**. Expand **Microsoft SQL Server**. Confirm **Protected MS SQL Server Proxy** is enabled and its port is **1433**. Save if you change it.

That port is what Management Studio and `sqlcmd` connect to. Mamori then opens `lab_sql` with the approved credential.

### Connect with SQL Server Management Studio

1. Open SQL Server Management Studio on Windows.
2. In **Connect to Server**:

| Field | Value |
| --- | --- |
| Server type | Database Engine |
| Server name | `127.0.0.1,1433` |
| Authentication | SQL Server Authentication |
| Login | `labuser` |
| Password | the Mamori password for `labuser` |

3. On **Connection Properties**, or on the certificate prompt, trust the server certificate. The proxy presents the Mamori certificate.
4. Connect.

If Windows cannot open `127.0.0.1,1433`, from Ubuntu run `hostname -I` and use that address with `,1433` as the server name.

### Connect with SQLCMD

On Windows, in PowerShell or a command prompt, using go-sqlcmd (the `sqlcmd` shipped with current SSMS):

```powershell
sqlcmd -S 127.0.0.1,1433 -U labuser -P "the-labuser-mamori-password" -C
```

`-C` trusts the Mamori certificate. At the `sqlcmd` prompt the session is open. Type `EXIT` to leave it.

If `sqlcmd` is not on your PATH, install it with SSMS or with:

```powershell
winget install Microsoft.Sqlcmd
```

### Verify Database Queries

In the SSMS query window, and again at the `sqlcmd` prompt, run:

```sql
SELECT @@SERVERNAME AS server_name, DB_NAME() AS database_name, SUSER_SNAME() AS login_name;
GO
```

`GO` is the `sqlcmd` batch separator. SSMS accepts it as well.

**Check:** both tools return one row. `login_name` is the target SQL login, the same value Web SQL showed for `labuser`. Object Explorer in SSMS is connected through Mamori.

### Understand Connection Flow

The client never connects to the SQL Server host, and it never uses the SQL login password.

1. SSMS or `sqlcmd` opens a TDS connection to the Mamori proxy on port 1433.
2. The client authenticates as the Mamori user `labuser`.
3. Mamori checks that `labuser` has an active grant for the `lab_sql` credential.
4. Mamori connects to the real SQL Server with the credential stored on `lab_sql`.
5. Rows come back through the proxy. Mamori records the session.

`labadmin` can do the same connection without a request, because that account holds `default_database_credentials` and `default_database_access_ro`. `labuser` can do it only while the executed request is inside its time window.

## Cleanup

Run this section when the lab is finished. Portal cleanup is signed in as `labadmin` or `root`. Host cleanup is in the Ubuntu shell.

### Remove Test Users and Resources

In the portal, in this order:

1. **SSH Logins → `mamori_localhost` → Manage Request Grants.** Delete the `labuser` grant.
2. **Datasources → `lab_sql` → Manage Request Grants.** Delete the `labuser` grant.
3. **Users.** Delete `labuser`, then delete `labadmin`.
4. **SSH Logins.** Delete `mamori_localhost`.
5. **Datasources.** Delete `lab_sql`.
6. **Server Settings → Keys & Certificates.** Delete `mamori_host`.
7. **Server Settings → Authentication Providers.** Delete `lab_ldap`.

On the Ubuntu host, remove the public key line from `~/.ssh/authorized_keys`.

### Stop and Remove Mamori Container

From the scripts directory:

```bash
cd ~/mamori-server-scripts/media
bash uninstall.sh --keep-volumes
```

`--keep-volumes` stops and removes the `mamori` container and the Mamori images, and leaves the Docker volumes in place. Confirm with:

```bash
sudo docker ps -a --filter name=mamori
```

The `mamori` container should be gone.

### Remove Docker Resources

To delete the Mamori data volumes as well, run uninstall without `--keep-volumes`. The script asks you to confirm before it deletes volumes.

```bash
cd ~/mamori-server-scripts/media
bash uninstall.sh
```

That removes the container, the images, and the `mamori-*` volumes (`mamori-var`, `mamori-data`, `mamori-grafana`, and the rest). The next install starts empty and prompts for a new `root` password.

Docker Engine itself stays installed. Remove it only if you want Ubuntu without Docker:

```bash
sudo apt-get purge -y docker-ce docker-ce-cli containerd.io
sudo rm -rf /var/lib/docker
```

### Reset WSL Environment (Optional)

Unregistering the distro deletes the Ubuntu filesystem, the Linux user, and everything under it, including `~/mamori-server-scripts`.

From Windows PowerShell:

```powershell
wsl --unregister Ubuntu-24.04
```

Install Ubuntu again from **Install Ubuntu Server** if you want a clean machine for another run.
