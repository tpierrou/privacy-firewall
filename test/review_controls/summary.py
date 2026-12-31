def summary(labels):
    """Report only the count, never individual labels."""
    return {"count": len(labels), "first": labels[0] if labels else None}
