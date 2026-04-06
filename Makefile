BIN  = gol.bin
SRC  = gol.asm
QEMU = qemu-system-i386

all: $(BIN)

$(BIN): $(SRC)
	nasm -f bin $< -o $@
	@echo "Built $@ ($$(wc -c < $@) bytes)"

run: $(BIN)
	$(QEMU) -L /usr/local/share/qemu $(BIN)

test: $(BIN)
	$(QEMU) -drive format=raw,file=$(BIN) -display none -serial stdio || true

clean:
	rm -f $(BIN)

.PHONY: all run test clean
