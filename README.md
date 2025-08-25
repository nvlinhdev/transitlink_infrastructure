# Infrastructure Repository

This repository contains the infrastructure setup for the **Transit Link** project.  
The system is managed with **Docker Compose** and can be deployed either manually or automatically with **Ansible**.

---

## 📂 Directory Structure

You need two repositories located at the same root folder:

/project-root
│── /infrastructure
│── /transit-link-backend


---

## 🚀 Getting Started

### 1. Clone repositories
```bash
git clone https://gitlab.com/sep490_g80/infrastructure.git
git clone https://gitlab.com/sep490_g80/transit-link-backend.git

⚠️ Make sure to clone both infrastructure and transit-link-backend into the same root folder.

2. Environment configuration

Move into the Docker folder:

cd infrastructure/docker


Create environment files based on the example:

cp .env.example .env.local
cp .env.example .env.prod


Edit .env.local or .env.prod according to your needs.

3. Run with Docker Compose
🖥️ Local development
docker compose \
  -f compose.yaml \
  -f compose.local.yaml \
  --env-file .env.local \
  up -d

🌐 Production
docker compose \
  -f compose.yaml \
  -f compose.prod.yaml \
  -f compose.api.yaml \
  -f compose.web.yaml \
  --env-file .env.prod \
  up -d

4. Deploy with Ansible (optional)

Instead of manual steps, you can deploy automatically using Ansible.

Move into the Ansible folder:

cd infrastructure/ansible


Run the desired playbook:

ansible-playbook ./playbook/<playbook-name>.yaml \
  --ask-vault-pass \
  --ask-become-pass

📌 Notes

Make sure Docker, Docker Compose, and (if needed) Ansible are installed.

Update variables inside .env.local or .env.prod to match your environment.

The transit-link-backend repository is required for the backend service.
