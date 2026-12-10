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

**Manage**:
To rename or delete an **Account**, invite people to it, remove its **Members** or pending invites, or change its **Shares**. Only **Members** manage an account.
