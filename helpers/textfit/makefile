all: bin/textfit

bin/textfit: textfit.swift | bin
	swiftc -O textfit.swift -o bin/textfit

bin:
	mkdir -p bin
