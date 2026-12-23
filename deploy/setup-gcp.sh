#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:?set PROJECT_ID first}"
REGION="${REGION:-us-central1}"
GITHUB_REPO="${GITHUB_REPO:-Aayushkumar-gupta/corneoscope}"
MODEL_FILE="${MODEL_FILE:-$HOME/clause-model-v2.joblib}"
BUCKET="$PROJECT_ID-models"

test -f "$MODEL_FILE" || { echo "Upload $MODEL_FILE first"; exit 1; }

gcloud config set project "$PROJECT_ID"
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')
RUN_SA="corneoscope-run@$PROJECT_ID.iam.gserviceaccount.com"
DEPLOY_SA="corneoscope-deploy@$PROJECT_ID.iam.gserviceaccount.com"
POOL="projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github"

echo "== APIs"
gcloud services enable run.googleapis.com artifactregistry.googleapis.com \
  secretmanager.googleapis.com iamcredentials.googleapis.com sts.googleapis.com \
  storage.googleapis.com

echo "== Image repository, keeping the 3 newest images"
gcloud artifacts repositories create corneoscope --repository-format=docker \
  --location="$REGION"
cat > /tmp/cleanup-policy.json <<'POLICY'
[
  {"name": "keep-newest", "action": {"type": "Keep"},
   "mostRecentVersions": {"keepCount": 3}},
  {"name": "delete-older", "action": {"type": "Delete"},
   "condition": {"tagState": "any", "olderThan": "1d"}}
]
POLICY
gcloud artifacts repositories set-cleanup-policies corneoscope --location="$REGION" \
  --policy=/tmp/cleanup-policy.json --no-dry-run

echo "== Private bucket with the clause model"
gcloud storage buckets create "gs://$BUCKET" --location="$REGION" \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage cp "$MODEL_FILE" "gs://$BUCKET/clause-model-v2.joblib"

echo "== API key in Secret Manager"
API_KEY=$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")
printf '%s' "$API_KEY" | gcloud secrets create corneoscope-api-key --data-file=-

echo "== Service accounts"
gcloud iam service-accounts create corneoscope-run --display-name="Corneoscope service"
gcloud iam service-accounts create corneoscope-deploy \
  --display-name="Corneoscope deploys from GitHub"

gcloud secrets add-iam-policy-binding corneoscope-api-key \
  --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor
gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" \
  --member="serviceAccount:$RUN_SA" --role=roles/storage.objectViewer

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$DEPLOY_SA" --role=roles/run.developer --condition=None
gcloud artifacts repositories add-iam-policy-binding corneoscope --location="$REGION" \
  --member="serviceAccount:$DEPLOY_SA" --role=roles/artifactregistry.writer
gcloud iam service-accounts add-iam-policy-binding "$RUN_SA" \
  --member="serviceAccount:$DEPLOY_SA" --role=roles/iam.serviceAccountUser

echo "== GitHub sign-in, only from main of $GITHUB_REPO"
gcloud iam workload-identity-pools create github --location=global \
  --display-name="GitHub Actions"
gcloud iam workload-identity-pools providers create-oidc corneoscope \
  --location=global --workload-identity-pool=github \
  --display-name="corneoscope repository" \
  --issuer-uri="https://token.actions.githubusercontent.com" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" \
  --attribute-condition="assertion.repository == '$GITHUB_REPO' && assertion.ref == 'refs/heads/main'"
gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SA" \
  --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/$POOL/attribute.repository/$GITHUB_REPO"

echo "== Public placeholder service, replaced by the first deploy"
gcloud run deploy corneoscope --image=us-docker.pkg.dev/cloudrun/container/hello \
  --region="$REGION" --allow-unauthenticated --max-instances=1

cat <<DONE

Done. Save this API key in your password manager. It is shown only now:

  $API_KEY

Add these repository variables in GitHub (Settings, Secrets and variables,
Actions, Variables):

  GCP_PROJECT_ID                  $PROJECT_ID
  GCP_REGION                      $REGION
  GCP_WORKLOAD_IDENTITY_PROVIDER  $POOL/providers/corneoscope
  GCP_DEPLOY_SERVICE_ACCOUNT      $DEPLOY_SA
  GCP_RUN_SERVICE_ACCOUNT         $RUN_SA
  GCP_MODEL_BUCKET                $BUCKET
DONE
