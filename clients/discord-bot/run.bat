@echo off
cd /d "%~dp0"
if not exist node_modules npm ci --no-audit --no-fund
npm run build
node dist\bot.js
