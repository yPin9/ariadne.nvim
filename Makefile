# ariadne.nvim
#
#   make test          跑全部 headless 測試
#   make test-one T=hexpeek
#   make demo          實機 demo（真的渲染，把畫面內容印出來）
#   make demo-one T=keyhint
#   make docs          重新產生 doc/tags（改過 doc/*.txt 之後跑）
#   make fmt           stylua 排版（有裝才會跑）
#   make check         test + docs 一起（提交前跑這個）
#
# nvim 不在 PATH 裡的話：make test NVIM=~/.local/bin/nvim

NVIM ?= nvim
T ?=

.PHONY: test test-one demo demo-one docs fmt check clean

test:
	@NVIM=$(NVIM) ./tests/run.sh

test-one:
	@test -n "$(T)" || (echo "用法：make test-one T=hexpeek"; exit 1)
	@NVIM=$(NVIM) ./tests/run.sh $(T)

demo:
	@NVIM=$(NVIM) ./demo.sh

demo-one:
	@test -n "$(T)" || (echo "用法：make demo-one T=keyhint"; exit 1)
	@NVIM=$(NVIM) ./demo.sh $(T)

docs:
	@$(NVIM) --clean --headless -c "helptags doc" -c "q" && echo "doc/tags 已更新"

fmt:
	@command -v stylua >/dev/null 2>&1 \
		&& stylua lua/ plugin/ tests/ demo.lua example-config.lua \
		|| echo "沒裝 stylua，跳過（cargo install stylua）"

check: test docs
	@echo "OK"

clean:
	@rm -f doc/tags
