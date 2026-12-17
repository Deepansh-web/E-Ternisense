# Architecture
YouTube -> ingestion -> extraction (vision LLM) -> PostgreSQL (stats)
                     -> transcripts -> chunks -> pgvector (RAG)
PostgreSQL + pgvector -> FastAPI -> Next.js dashboard
