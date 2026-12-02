#!/bin/sh
# Writes backend/.env once, with a JWT signing secret unique to this VM.
# API keys are never baked into the appliance: add GEMINI_API_KEY or
# DEEPGRAM_API_KEY to this file yourself, then `sudo systemctl restart advisor-backend`.
ENV_FILE=/opt/advisor/backend/.env
[ -f "$ENV_FILE" ] && exit 0
umask 077
{
  echo "# Created on first boot. Add optional keys below, then: sudo systemctl restart advisor-backend"
  echo "JWT_SECRET=$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')"
  echo "CORS_ORIGINS=http://localhost:5173"
  echo "# LLM_PROVIDER=gemini"
  echo "# GEMINI_API_KEY="
  echo "# DEEPGRAM_API_KEY="
} > "$ENV_FILE"
