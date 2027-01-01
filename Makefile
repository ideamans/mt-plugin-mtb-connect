# MtbConnect（mtb を管理画面の「許可」で MT に接続する無料のプラグイン）

VERSION := $(shell sed -n 's/^version: *//p' plugins/MtbConnect/config.yaml | head -1)
MT_LIB  ?= ../mt-launcher/mt/MT-9.3.1

.PHONY: check test e2e dist
CONTAINER ?= mt-launcher-mtb-connect

# 構文の確認（MT 本体のライブラリが要る。既定は mt-launcher の MT 9.3.1）。config.yaml を読めないと MT ごと起動しなくなる
check:
	perl -I$(MT_LIB)/extlib -MYAML::Syck -e 'YAML::Syck::LoadFile(shift) or die' plugins/MtbConnect/config.yaml
	for f in $$(find plugins/MtbConnect/lib -name '*.pm'); do perl -c -Iplugins/MtbConnect/lib -I$(MT_LIB)/lib -I$(MT_LIB)/extlib $$f || exit 1; done

# 共有部品（lib/MtbConnect/Shared/）の単体の試験。本物の MT の中で流す（mt-launcher のインスタンス mtb-connect）
test:
	docker exec -w /mt $(CONTAINER) prove -Ilib -Iextlib /plugins-extra/MtbConnect/t/shared

# 通しの試験。mt-launcher のインスタンス mtb-connect（MT 9.3.1・localhost:8093）と、隣の ../mtb を使う
#   (cd ../mt-launcher && ./launcher up mtb-connect --keep) を先に
e2e:
	./e2e/run.sh

# 配る zip（dist/MtbConnect-<版>.zip）。展開した MtbConnect を MT の plugins/ に置く
dist:
	rm -rf dist/MtbConnect dist/MtbConnect-$(VERSION).zip && mkdir -p dist/MtbConnect
	cp -R plugins/MtbConnect/config.yaml plugins/MtbConnect/lib plugins/MtbConnect/tmpl dist/MtbConnect/
	cp LICENSE dist/MtbConnect/
	find dist/MtbConnect -name .DS_Store -delete
	cd dist && zip -qr MtbConnect-$(VERSION).zip MtbConnect
	@echo dist/MtbConnect-$(VERSION).zip
