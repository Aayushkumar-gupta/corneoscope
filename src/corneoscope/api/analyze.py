import logging
import time
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Depends, File, Request, UploadFile

from corneoscope.api.auth import require_api_key
from corneoscope.classify.model import ClauseModel
from corneoscope.core.config import settings
from corneoscope.core.errors import AppError
from corneoscope.pipeline.analyze import analyze_document
from corneoscope.schemas.analysis import AnalyzeResponse

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/api/v1", tags=["analyze"], dependencies=[Depends(require_api_key)]
)


def load_clause_model(path: Path) -> ClauseModel | None:
    if not path.exists():
        logger.warning("No clause model at %s, /api/v1/analyze will answer 503", path)
        return None
    started = time.perf_counter()
    model = ClauseModel.load(path)
    logger.info(
        "Loaded clause model %s in %.1f s", path.name, time.perf_counter() - started
    )
    return model


def get_model(request: Request) -> ClauseModel:
    model = getattr(request.app.state, "clause_model", None)
    if model is None:
        raise AppError(
            503,
            "model_not_available",
            "The clause model is not available on this server",
        )
    return model


@router.post("/analyze")
async def analyze(
    file: Annotated[UploadFile, File()],
    model: Annotated[ClauseModel, Depends(get_model)],
) -> AnalyzeResponse:
    max_bytes = settings.MAX_UPLOAD_MB * 1024 * 1024
    content = await file.read(max_bytes + 1)
    if len(content) > max_bytes:
        raise AppError(
            413, "file_too_large", f"File is larger than {settings.MAX_UPLOAD_MB} MB"
        )
    return await analyze_document(
        content, file.filename, model, settings.MODEL_PATH.stem
    )
