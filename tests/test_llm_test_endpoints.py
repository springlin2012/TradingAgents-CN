"""验证配置中心两个测试入口的目标地址，不发送真实请求。"""

import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
import requests

from app.models.config import LLMConfig
from app.services.config_service import ConfigService


@pytest.fixture
def post(monkeypatch):
    response = Mock(status_code=200, headers={}, text="OK")
    response.json.return_value = {
        "choices": [{"message": {"content": "OK"}}],
        "content": [{"type": "text", "text": "OK"}],
        "output_text": "OK",
    }
    mock = Mock(return_value=response)
    monkeypatch.setattr(requests, "post", mock)
    return mock


def service_for(name, base):
    provider = {
        "name": name,
        "api_key": "dummy-test-key-12345",
        "default_base_url": base,
        "test_model": "configured-model",
    }
    service = ConfigService()
    service.db = SimpleNamespace(
        llm_providers=SimpleNamespace(find_one=AsyncMock(return_value=provider))
    )
    return service


@pytest.mark.parametrize("name,endpoint", [
    ("deepseek", "chat/completions"),
    ("dashscope", "chat/completions"),
    ("qwen", "chat/completions"),
    ("openrouter", "chat/completions"),
    ("openai", "responses"),
    ("anthropic", "messages"),
    ("qianfan", "chat/completions"),
    ("custom_aggregator", "chat/completions"),
])
@pytest.mark.parametrize("full_url", [False, True])
def test_provider_uses_configured_url_and_model(post, name, endpoint, full_url):
    base = "https://gateway.invalid/proxy/v1"
    expected = f"{base}/{endpoint}"
    service = service_for(name, (expected if full_url else base) + "/")
    result = asyncio.run(service.test_provider_api("0123456789abcdef01234567"))
    assert result["success"], result
    post.assert_called_once()
    assert post.call_args.args[0] == expected
    request = post.call_args.kwargs
    assert request["json"]["model"] == "configured-model"
    if name == "anthropic":
        assert request["headers"]["x-api-key"] == "dummy-test-key-12345"
    else:
        assert request["headers"]["Authorization"] == "Bearer dummy-test-key-12345"
    assert ("input" in request["json"]) == (name == "openai")


@pytest.mark.parametrize("name", ["deepseek", "dashscope", "openrouter", "openai",
                                  "anthropic", "qianfan", "custom_aggregator"])
@pytest.mark.parametrize("override", [False, True])
def test_model_url_precedence(post, name, override):
    base = "https://vendor.invalid/v4"
    full = "https://model.invalid/v1/chat/completions"
    config = LLMConfig(provider=name, model_name="deepseek-v4-flash",
                       api_base=full if override else None)
    result = asyncio.run(service_for(name, base).test_llm_config(config))
    assert result["success"], result
    assert post.call_args.args[0] == (full if override else base + "/chat/completions")
    assert post.call_args.kwargs["json"]["model"] == config.model_name


@pytest.mark.parametrize("name,url", [
    ("deepseek", "https://api.deepseek.com/chat/completions"),
    ("dashscope", "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"),
    ("openrouter", "https://openrouter.ai/api/v1/chat/completions"),
    ("openai", "https://api.openai.com/v1/responses"),
    ("anthropic", "https://api.anthropic.com/v1/messages"),
    ("qianfan", "https://qianfan.baidubce.com/v2/chat/completions"),
])
def test_provider_default_endpoint(post, name, url):
    service = service_for(name, None)
    result = asyncio.run(service.test_provider_api("0123456789abcdef01234567"))
    assert result["success"], result
    assert post.call_args.args[0] == url


@pytest.mark.parametrize("name", ["openai", "anthropic"])
def test_provider_explicit_chat_endpoint(post, name):
    url = "https://proxy.invalid/v1/chat/completions"
    result = asyncio.run(service_for(name, url).test_provider_api("0123456789abcdef01234567"))
    assert result["success"], result
    assert post.call_args.args[0] == url
    assert "messages" in post.call_args.kwargs["json"]
    assert "Authorization" in post.call_args.kwargs["headers"]


@pytest.mark.parametrize("name,endpoint", [("openai", "responses"), ("anthropic", "messages")])
def test_model_explicit_native_endpoint(post, name, endpoint):
    url = f"https://proxy.invalid/v1/{endpoint}"
    config = LLMConfig(provider=name, model_name="model", api_base=url)
    result = asyncio.run(service_for(name, None).test_llm_config(config))
    assert result["success"], result
    assert post.call_args.args[0] == url
    assert ("input" in post.call_args.kwargs["json"]) == (name == "openai")


@pytest.mark.parametrize("name,base", [
    ("custom_aggregator", None),
    ("deepseek", "invalid-url"),
    ("deepseek", "https://proxy.invalid/v1/messages"),
])
def test_missing_or_incompatible_address_does_not_send_key(post, name, base):
    service = service_for(name, base)
    result = asyncio.run(service.test_provider_api("0123456789abcdef01234567"))
    assert not result["success"]
    post.assert_not_called()


@pytest.mark.parametrize("model", ["deepseek-v4-flash", "deepseek-flash"])
def test_proxy_unauthorized_never_retries_official_endpoint(post, model):
    post.return_value.status_code = 401
    config = LLMConfig(provider="deepseek", model_name=model)
    service = service_for("deepseek", "https://proxy.invalid/v1/")
    result = asyncio.run(service.test_llm_config(config))
    assert not result["success"]
    assert "401" in result["message"]
    post.assert_called_once()
    assert post.call_args.args[0] == "https://proxy.invalid/v1/chat/completions"
    assert post.call_args.kwargs["json"]["model"] == model
