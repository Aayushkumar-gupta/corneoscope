FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

COPY requirements.txt .
RUN pip install -r requirements.txt

COPY pyproject.toml .
COPY src ./src
RUN pip install --no-deps . && rm -rf build

RUN useradd --uid 10001 --no-create-home app
USER app

EXPOSE 8080
CMD ["uvicorn", "corneoscope.main:app", "--host", "0.0.0.0", "--port", "8080"]
