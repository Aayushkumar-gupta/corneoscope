import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from corneoscope.api import analyze, extract, health
from corneoscope.api.errors import install_error_handling
from corneoscope.core.config import settings

logging.basicConfig(
    level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s"
)


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    app.state.clause_model = analyze.load_clause_model(settings.MODEL_PATH)
    yield
    app.state.clause_model = None


app = FastAPI(title=settings.APP_NAME, lifespan=lifespan)
install_error_handling(app)
app.include_router(health.router)
app.include_router(extract.router)
app.include_router(analyze.router)
