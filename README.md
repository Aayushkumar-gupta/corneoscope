# Corneoscope

[![CI](https://github.com/Aayushkumar-gupta/corneoscope/actions/workflows/ci.yml/badge.svg)](https://github.com/Aayushkumar-gupta/corneoscope/actions/workflows/ci.yml)
![Python 3.13](https://img.shields.io/badge/python-3.13-blue)
![FastAPI](https://img.shields.io/badge/api-FastAPI-009688)
[![Ruff](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/astral-sh/ruff/main/assets/badge/v2.json)](https://github.com/astral-sh/ruff)
[![pre-commit](https://img.shields.io/badge/pre--commit-enabled-brightgreen?logo=pre-commit)](https://pre-commit.com)

A document intelligence API for structured extraction, validation and comparison,
with evidence for every extracted value.

**Status:** early development. The upload endpoint checks files, reads PDF text and
accepts an extraction schema; no fields are extracted yet. The analyze endpoint splits
a contract into clauses that cite their pages and labels each clause with a model
trained here on [CUAD](#train-the-clause-model).

## Setup

Requires Python 3.13.

```bash
git clone https://github.com/Aayushkumar-gupta/corneoscope.git
cd corneoscope
python3.13 -m venv venv
source venv/bin/activate
pip install -r requirements-dev.txt
pip install -e .
cp .env.example .env
pre-commit install
```

Then set `API_KEY` in `.env` to a random value of at least 32 characters. This
command prints one:

```bash
python -c "import secrets; print(secrets.token_urlsafe(32))"
```

## Configuration

Settings are read from `.env`, and environment variables override it.

| Setting | Default | What it does |
| --- | --- | --- |
| `API_KEY` | None, required | Key every `/api/v1` request must send; at least 32 characters |
| `MAX_UPLOAD_MB` | `15` | Largest upload accepted |
| `MAX_PAGES` | `100` | Most pages a PDF may have |
| `MODEL_PATH` | `models/clause-model-v2.joblib` | Clause model used by `/api/v1/analyze` |
| `APP_NAME` | `Corneoscope` | Name shown in the API docs |

## Run

```bash
uvicorn corneoscope.main:app --reload
```

API docs are at http://localhost:8000/docs.

## Run with Docker

The image holds the code only. The key comes from `.env` and the model from a
mounted folder, as on the server:

```bash
docker build -t corneoscope .
docker run --rm -p 8080:8080 --env-file .env \
  -e MODEL_PATH=/models/clause-model-v2.joblib \
  -v "$PWD/models:/models:ro" corneoscope
```

API docs are at http://localhost:8080/docs. The server refuses to start without
`API_KEY`, or with a model saved by another scikit-learn version.

## Authentication

Every `/api/v1` route needs the key from `API_KEY` in an `Authorization: Bearer`
header. `/health` and the API docs stay open. In the docs, click **Authorize** and
paste the key to try the routes.

## Upload a document

`POST /api/v1/extract` takes two form parts:

- `file`: one PDF, PNG or JPEG file up to 15 MB (`MAX_UPLOAD_MB`). A PDF can have up
  to 100 pages (`MAX_PAGES`). The type is read from the file's content, not its name.
- `schema`: a JSON string listing the fields to extract, described in
  [Extraction schema](#extraction-schema).

The text of every PDF page is read, and pages a person should check get a warning
with the page number:

- `no_text_layer`: the page has no text, such as a scan. Images always get it,
  because OCR is not available yet.
- `low_text_quality`: more than 10% of the page's characters are unreadable, which
  happens when a PDF's fonts do not map to real letters.

Field extraction is not available yet, so every field comes back with status
`error` and an `extraction_not_available` warning.

```bash
export API_KEY=$(grep '^API_KEY=' .env | cut -d= -f2)
curl -H "Authorization: Bearer $API_KEY" -F "file=@invoice.pdf" \
  -F 'schema={"fields": {"invoice_number": {"type": "string", "required": true}}}' \
  http://localhost:8000/api/v1/extract
```

```json
{
  "status": "parsed",
  "document": {
    "id": "doc_5114269d513347c8a90895570138f67b",
    "filename": "invoice.pdf",
    "media_type": "application/pdf",
    "size_bytes": 48213,
    "sha256": "5aea7a7a5e33d66d021fd52802ceb64ac5b8f377b2be55fddca8607f093ce3ce",
    "pages": 2
  },
  "schema_name": null,
  "schema_version": "1.0",
  "fields": {
    "invoice_number": {
      "key": "invoice_number",
      "value": null,
      "raw_value": null,
      "status": "error",
      "review_required": false,
      "evidence": [],
      "confidence": null,
      "warnings": [
        {
          "code": "extraction_not_available",
          "message": "Field extraction is not available yet",
          "page": null
        }
      ]
    }
  },
  "warnings": [
    {
      "code": "no_text_layer",
      "message": "Page 2 has no text layer; OCR is not available yet",
      "page": 2
    }
  ]
}
```

## Split a contract into clauses

```bash
python -m corneoscope.clauses contract.pdf
```

It takes a PDF. Run it from the project folder, since reading a PDF loads the
settings from `.env`.
It prints every clause with its number, heading and pages, then lists the pages that
need a person's review:

```text
[c1] MASTER SERVICES AGREEMENT (page 1)
    MASTER SERVICES AGREEMENT This Agreement is made between Acme and Beta.
[c2] 1.1 Definitions (page 1)
    1.1 "Services" means the work.
[c3] 2.1 TERMINATION (pages 1-2)
    2.1 Either party may end it on 30 days notice.
review: Page 3 has no text layer; OCR is not available yet
3 clauses from 3 pages
```

A clause starts at the beginning of a line with a section number (`12.`, `12.3`),
`Section 5`, `ARTICLE IV`, a short ALL-CAPS heading or a signature marker such as
`[Signature page follows]` or `IN WITNESS WHEREOF`. Lettered items such as `(a)` stay
inside their clause, and subsections take their section's heading. A heading can be
in capitals, Title Case or sentence case (`5.2 Grant-back license to Polestar
Technology`). A document with no headings is split into paragraphs.

- **Table of contents:** three or more numbered headings in a row that end in a page
  number (`8. TERM AND TERMINATION 5`) become one clause that ends with its page, so
  they are not taken for the real sections.
- **Several documents in one PDF:** numbering starts again after a signature marker or
  a heading such as `EXHIBIT A`, `SIDE LETTER` or `AMENDMENT AGREEMENT`.
- **Page furniture:** page numbers (`3`, `Page 3 of 10`, `2(5)`) and running headers or
  footers (a line at the top or bottom of at least 3 pages) are left out of the
  clause text.

Each clause records `start` and `end`, its character positions in the page texts
joined with a newline, so every clause can be traced back to its exact text.

## Train the clause model

```bash
python -m corneoscope.classify.train
```

It trains clause model v2 on [CUAD](https://www.atticusprojectai.org/cuad), 510
contracts labeled by lawyers, to label paragraphs with 12 clause types such as Governing
Law, Anti-Assignment and Cap On Liability. The first run downloads CUAD (106 MB) to
`data/cuad/`. Training takes about 3 minutes and saves the model and its scores to
`models/`. Neither folder is committed.

The model has two halves: one scores the whole text, one scores each sentence, and a
label's score is the mean of the whole-text score and the best sentence's. On 85
held-out contracts it scores 0.651 macro F1, 23.1 points above keyword rules (0.420).
The [model card](docs/model-card.md) has the score for each clause type and the
[dataset card](docs/dataset-card.md) has how the data is built and split.

## Analyze a contract

`POST /api/v1/analyze` takes one form part, `file`: a PDF with the same size and page
limits as uploads. It splits the PDF into clauses and labels each one with the clause
model, so [train the model](#train-the-clause-model) first; until then the endpoint
returns `503 model_not_available`.

```bash
curl -H "Authorization: Bearer $API_KEY" -F "file=@contract.pdf" \
  http://localhost:8000/api/v1/analyze
```

```json
{
  "status": "analyzed",
  "document": {
    "id": "doc_83070fedebbc485880476a1437e8784b",
    "filename": "contract.pdf",
    "media_type": "application/pdf",
    "size_bytes": 1077,
    "sha256": "9f88c2185c65c521e1b93820cb1e3b009f2b07a478be1101fd720a4615aa4334",
    "pages": 2
  },
  "model": "clause-model-v2",
  "clauses": [
    {
      "id": "c1",
      "number": "1",
      "heading": "GOVERNING LAW",
      "text": "1. GOVERNING LAW This Agreement is governed by the laws of New York.",
      "start": 0,
      "end": 68,
      "page_start": 1,
      "page_end": 1,
      "labels": [{"label": "Governing Law", "score": 0.9999903840658689, "threshold": 0.8}],
      "review_required": false,
      "evidence": [
        {
          "document_id": "doc_83070fedebbc485880476a1437e8784b",
          "page": 1,
          "text": "1. GOVERNING LAW\nThis Agreement is governed by the laws of New York.",
          "bbox": null,
          "method": "text_layer"
        }
      ],
      "warnings": []
    }
  ],
  "warnings": []
}
```

Each clause has:

| Key | Meaning |
| --- | --- |
| `labels` | Clause types whose score reached their threshold, highest score first |
| `score` | The model's output from 0 to 1; it ranks clauses but is not a calibrated probability |
| `threshold` | The score a label needs, tuned per label on validation contracts |
| `evidence` | The clause's exact text on each page it covers |
| `review_required` | `true` when one of the warnings below applies |

| Clause warning | When |
| --- | --- |
| `low_confidence` | A label's score is within 0.10 of its threshold, on either side |
| `long_clause` | Over 4,000 characters (99.7% of training paragraphs are shorter) |
| `page_needs_review` | On a page with a `no_text_layer` or `low_text_quality` warning |

The 0.10 margin is a fixed rule, not tuned on data. Images are rejected with
`unsupported_media_type`, because they need OCR. A 100-page contract is analyzed in
0.15 s on an M2 Mac with 8 GB, plus 0.25 s to load the model on the first request.

## Extraction schema

```json
{
  "schema_name": "invoice",
  "schema_version": "1.0",
  "fields": {
    "invoice_number": {"type": "string", "required": true},
    "total_amount": {"type": "decimal"},
    "currency": {"type": "enum", "values": ["USD", "EUR", "INR"]}
  }
}
```

`schema_name` is optional and `schema_version` defaults to `"1.0"`; both are
returned with the result. `fields` holds 1 to 50 fields, and each field takes:

| Key | Required | Rule |
| --- | --- | --- |
| `type` | Yes | `string`, `integer`, `decimal`, `date`, `boolean` or `enum` |
| `required` | No | `true` or `false` (default) |
| `description` | No | Up to 500 characters, to say what the field means |
| `values` | Only for `enum` | 1 to 50 allowed values; not allowed on other types |

Field names use lowercase letters, digits and underscores, start with a letter, and
are at most 64 characters. Unknown keys are rejected, so a typo such as `requird`
returns `invalid_schema` instead of being ignored.

Each field result has:

| Key | Meaning |
| --- | --- |
| `key` | The field name from the schema |
| `value` | The extracted value, or `null`; dates and decimals are strings |
| `raw_value` | The exact text the value came from, or `null` |
| `status` | `found`, `missing`, `ambiguous`, `unsupported` or `error` |
| `review_required` | `true` when a person should check the value |
| `evidence` | Where the value was found: page, text and position |
| `confidence` | Always `null` until it can be calibrated on labeled data |
| `warnings` | Problems found while extracting this field |

## Errors

Every error response has the same shape, and every response, success or error,
carries an `X-Request-ID` header with the same ID:

```json
{
  "error": {
    "code": "not_found",
    "message": "Not Found",
    "request_id": "req_0d5670b7f6ca4020883991463feba29e"
  }
}
```

| HTTP | Code | When |
| --- | --- | --- |
| 400 | `invalid_request` | The request failed validation; `details` lists each problem |
| 400 | `invalid_schema` | The `schema` part is not valid; `details` lists each problem |
| 401 | `unauthorized` | Missing or wrong API key |
| 404 | `not_found` | Unknown route |
| 405 | `method_not_allowed` | Wrong HTTP method for the route |
| 413 | `file_too_large` | Upload is over `MAX_UPLOAD_MB` |
| 413 | `too_many_pages` | PDF has more pages than `MAX_PAGES` |
| 415 | `unsupported_media_type` | Not a PDF, PNG or JPEG; `/analyze` takes PDFs only |
| 422 | `unreadable_document` | PDF is damaged or password protected |
| 500 | `internal_error` | Unexpected server error; details are logged, never returned |
| 503 | `model_not_available` | No clause model at `MODEL_PATH` |

Quote the `request_id` when reporting a problem; the server log records the same ID.

## Test and lint

```bash
pytest
ruff check .
ruff format --check .
```

The pre-commit hooks run Ruff and the whitespace checks on every commit. To run
them on all files: `pre-commit run --all-files`.

## Dependencies

`requirements.in` and `requirements-dev.in` list the packages this project uses
directly. `requirements.txt` and `requirements-dev.txt` are generated from them and
pin every package, including the ones those depend on, so a laptop, CI and the
Docker image install the same versions. After changing an `.in` file, regenerate
both:

```bash
pip-compile --allow-unsafe --strip-extras requirements.in -o requirements.txt
pip-compile --allow-unsafe --strip-extras requirements-dev.in -o requirements-dev.txt
pip install -r requirements-dev.txt
```

scikit-learn changes only together with retraining the clause model, so Dependabot
skips it.

## Deploy

Every push to `main` that passes the tests is deployed to Google Cloud Run by the
`deploy` job in `.github/workflows/ci.yml`:

1. GitHub signs in to Google Cloud with Workload Identity Federation, so no
   long-lived key is stored in GitHub.
2. The job builds the Docker image, tagged with the commit, and pushes it to
   Artifact Registry.
3. `gcloud run services replace` applies `deploy/service.yaml`: 1 vCPU, 1 GiB, at
   most one instance, scaling to zero when idle.
4. The job calls `/health` on the live service and fails if it does not answer.

On the server, the clause model is read from a Cloud Storage bucket mounted at
`/models`, and `API_KEY` comes from Secret Manager. To ship a retrained model,
upload it to the bucket and deploy again.

First-time setup runs once in Cloud Shell, in a project with billing linked.
Upload `models/clause-model-v2.joblib` and `deploy/setup-gcp.sh` to the Cloud Shell
home folder, then:

```bash
PROJECT_ID=your-project-id bash setup-gcp.sh
```

It enables the APIs, creates the image repository, the private model bucket, the
API key secret, one service account for the service and one for deploys, and the
sign-in that only `main` of this repository can use. It prints the API key once
and the values for the variables below.

The job is skipped until the repository variables below are set (Settings,
Secrets and variables, Actions, Variables). None of them is a secret.

| Variable | What it holds |
| --- | --- |
| `GCP_PROJECT_ID` | Google Cloud project ID |
| `GCP_REGION` | Cloud Run and Artifact Registry region, such as `us-central1` |
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | Full name of the GitHub provider in the identity pool |
| `GCP_DEPLOY_SERVICE_ACCOUNT` | Service account the deploy job acts as |
| `GCP_RUN_SERVICE_ACCOUNT` | Service account the running service acts as |
| `GCP_MODEL_BUCKET` | Bucket that holds `clause-model-v2.joblib` |

## License

All rights reserved. See [LICENSE](LICENSE).
