ASM = nasm
LD = ld
AFLAGS = -f elf64 -g -F dwarf

all: server client

server: server.o
	$(LD) -o $@ $^

client: client.o
	$(LD) -o $@ $^

%.o: %.asm
	$(ASM) $(AFLAGS) -o $@ $<


run:
	./run_all.sh

debug:
	./run_all_debug.sh	

clean:
	rm -f *.o server client

