# Radar

The Radar web app, where people see and run their pods, networks and speed tests through accounts.

## Accounts

**Account**:
The unit that owns pods, networks and their test results. People reach it as **Members** or as **Guests**.
_Avoid_: workspace

**Member**:
A user who belongs to an **Account** directly. Every member can **Manage** the account.
_Avoid_: owner, account user

**Share**:
A grant from one **Account** to another that makes every **Member** of the receiving account a **Guest** of the sharing one. It lets a core account organize its sub-accounts.
_Avoid_: delegation, delegated access

**Guest**:
A user who reaches an **Account** through a **Share** without being its **Member**. A guest uses the account, including moving its pods and networks to other accounts they can reach, but does not **Manage** it.
_Avoid_: delegated user, shared user

**Super user**:
A Radar staff user who can use and **Manage** every **Account**. A super user who turns this off acts as any other user.
_Avoid_: admin

**Manage**:
To rename or delete an **Account**, invite people to it, remove its **Members** or pending invites, or change its **Shares**. Only an account's **Members** and **Super users** manage it.

## Speed tests

**Period average**:
The mean speed of every test that a network or a pod ran in a period, each test counted once. The dashboard map widget, the network page and the pod page show it. The map widget counts whole hours, so each of its periods starts at the top of the hour that holds the period's start.
_Avoid_: median, average of hourly medians
