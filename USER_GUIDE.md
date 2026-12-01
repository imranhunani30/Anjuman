
---

### File 2: `USER_GUIDE.md` - For Using The App

Create file `ngo_app/USER_GUIDE.md` and paste this:

```markdown
# NGO Bachat Gat App - User Guide

## Who Can Use This App?

| Role | Username Example | What They Can Do |
| --- | --- | --- |
| Super Admin (You) | superadmin | Create NGO, Create NGO Admin, Reset NGO Admin Password |
| NGO Admin | xyzadmin | Add Members, Collect Money, Approve Loans, Change Share Amount, See Reports, Reset Member Password |
| Member | xyz001, xyz002 | See Own Share, Own EMI, Own Loan Balance, Request Loan, Change Own Password |

## Part A: For Super Admin (App Owner)

### 1. Create New NGO

1. Login as Super Admin
2. Click Add New NGO
3. Fill:
   - NGO Full Name: e.g. Shri Ganesh Bachat Gat
   - Short Code: e.g. xyz (only small letters, 3-5 letters)
   - Share Amount: e.g. 1000
   - NGO Admin Name: e.g. Ramesh Patil
   - Set Admin Password: e.g. xyz@123
4. Click Create NGO

**Important:**
- If Short Code is already used, you will see error in red:
  > Short name already utilized. Please try another.
- Change the Short Code and try again. Do not use same code for two NGOs.
- After creation, Admin Username will be auto-created: xyzadmin
- Share this username + password with NGO Admin on WhatsApp / in person.

### 2. Reset NGO Admin Password

If xyzadmin forgets password:
1. Go to NGO List
2. Select xyz NGO
3. Click Reset Admin Password
4. Set new temporary password, e.g. xyz@123
5. Share with NGO Admin. He should change it after login.

## Part B: For NGO Admin (xyzadmin)

### 1. Login

1. Open App
2. Select Your NGO from dropdown: e.g. Shri Ganesh Bachat Gat
3. Enter Username: xyzadmin
4. Enter Password given by Super Admin
5. Click Login

**Note:** You must select correct NGO first. If you select wrong NGO, login will fail even if password is correct.

### 2. Add New Member

1. Go to Add Member
2. Enter Member Name: e.g. Suresh Kumar
3. Set Member Password: e.g. xyz@111
4. Click Create Member
5. App will auto-create username: xyz001, next member xyz002, and so on.
6. Share username + password with member.

Do NOT create member manually with same number. App handles numbering.

### 3. Collect Monthly Payment (Most Important Screen)

1. Go to Collection
2. You will see Fund Balance on top
3. For each member you will see:
   - Share Due: e.g. Rs 1000
   - EMI Due: e.g. Rs 2000 (if they have loan)
   - Total Due: Rs 3000

4. Click Collect for that member
5. A popup will show Actual Amount Received. By default it shows Total Due.
6. If member gives different amount in cash, e.g. Rs 4000, change it to 4000.
7. Click Mark Paid

**What happens automatically:**
- Date and Time are taken from your mobile automatically. You cannot change it.
- Share part goes to Share Account
- Extra amount goes to Loan EMI
- If member pays extra, remaining loan reduces, and new EMI is auto-calculated for remaining months
- Example: Loan Rs 24000, EMI Rs 2000 for 12 months. Member pays Rs 3000 EMI (1000 extra). Remaining becomes Rs 21000, New EMI becomes Rs 21000 / 11 = Rs 1909

### 4. Change Share Amount

1. Go to Collection > Settings icon
2. Enter New Share Amount: e.g. 1500
3. Click Save

This will apply from next collection. Old history will not change.

### 5. Loan - Approve / Disburse

1. Member requests loan from his app
2. You will see Pending Loans list
3. Check amount and tenure
4. Click Approve & Disburse

**Important:** Approve only after you have given cash to member in person. Once approved, status becomes Active and Fund Balance reduces.

### 6. Reports

Go to Reports:
- Fund Balance: Total Shares + Total EMIs - Total Loans Given = Cash in Hand
- Total Collected This Month
- Members Paid This Month
- Defaulters List: Members who have NOT paid for this month. Call them and collect.

### 7. Reset Member Password

If xyz001 forgets password:
1. Go to Profile > Reset Member Password
2. Enter Member Username: xyz001
3. Enter New Temporary Password: e.g. xyz@123
4. Click Reset
5. Tell member new password. Ask him to change it after login.

## Part C: For Member (xyz001)

### 1. Login

1. Open App
2. Select Your NGO
3. Enter Username: xyz001
4. Enter Password given by NGO Admin
5. Click Login

### 2. See My Account

You will see only your own data:
- Total Share Paid till now
- Total EMI Paid till now
- Active Loan Balance
- Payment History with date

You CANNOT see other members' data.

### 3. Request Loan

1. Go to Loans
2. Enter Loan Amount: e.g. 20000
3. Enter Tenure: e.g. 10 months
4. Click Request Loan
5. Wait for NGO Admin to approve. After approval, you will see EMI in your account.

### 4. Change Password

1. Go to Profile > Change Password
2. Enter Old Password
3. Enter New Password
4. Click Change Password

You can change anytime without Admin help.

### 5. Forgot Password?

Do NOT try to reset yourself. There is no Email / OTP in this app.
- Contact your NGO Admin in person or on phone
- He will reset your password and give you new temporary password
- Login with that and change it immediately

## Rules For All Users

1. Always select correct NGO before login
2. Never share your password with other members
3. NGO Admin should not share xyzadmin password with members
4. Super Admin should not share his password with NGO Admin
5. Always check Fund Balance after collection day
6. Do not delete app without noting your username and NGO name

## Example Flow

1. Super Admin creates NGO: xyz, Admin: xyzadmin
2. NGO Admin adds members: xyz001, xyz002, xyz003
3. Every month, NGO Admin collects: Share Rs 1000 + EMI Rs 2000 = Rs 3000 per member
4. Member xyz001 takes loan Rs 24000, Admin approves, gives cash
5. Next month, xyz001 pays Rs 4000 (Share 1000 + EMI 3000 extra). Loan reduces faster.
6. End of month, Admin checks Reports, sees who has not paid, follows up.