# NGO Bachat Gat App - Build Guide

## What Is This App?
An app for NGOs / Bachat Gat to manage:
- NGO creation by Super Admin
- Members with auto usernames like xyz001, xyz002
- Monthly Share collection
- Loans with flexible EMI
- Fund Balance, Defaulter List, Reports
- Password change + Reset via Admin (No Email / SMS)

## Tech Used
- Flutter
- Firebase Firestore
- Firebase Auth (for security rules)

## Step 1: Install Tools

1. Install Flutter:
   - Download from flutter.dev
   - Extract to C:\src\flutter
   - Add C:\src\flutter\bin to Windows Environment Variables > Path
   - Run: flutter doctor

2. Install Android Studio:
   - Download from developer.android.com/studio
   - Install SDK Platform: Android 14 (API 34)
   - Install SDK Tools: Build-Tools, Platform-Tools, Emulator, Command-line Tools
   - Run: flutter doctor --android-licenses (press y for all)

3. Install VS Code:
   - Download from code.visualstudio.com
   - Install Flutter extension

## Step 2: Create Project

```bash
flutter create ngo_app
cd ngo_app