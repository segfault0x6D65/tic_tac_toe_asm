BITS 64

%define SYS_SOCKET 41
%define SYS_CONNECT 42
%define SYS_WRITE 1
%define SYS_READ 0
%define SYS_EXIT 60

%define AF_INET 2
%define SOCK_STREAM 1
%define STDIN 0
%define STDOUT 1

section .data
server_addr:
    dw AF_INET
    dw 0x901F          ; Port 8080 (0x1F90 → 0x901F in little endian)
    dd 0x0100007F      ; 127.0.0.1 (localhost)
    times 8 db 0
server_addr_len: equ $ - server_addr

msg_prompt: db "> ", 0
msg_prompt_len: equ $ - msg_prompt

msg_test_len: equ 2

section .bss
recv_buf:  resb 512
input_buf: resb 8
tx_header: resb 2
server_fd:  resq 1

section .text
global _start

_start:
    ; Create Socket
    mov rax, SYS_SOCKET
    mov rdi, AF_INET
    mov rsi, SOCK_STREAM
    xor rdx, rdx
    syscall
    mov [server_fd], rax              ; Save client_fd

    ;´Mit Server verbinden
    mov rax, SYS_CONNECT
    mov rdi, [server_fd]
    lea rsi, [rel server_addr]
    mov rdx, server_addr_len
    syscall

.loop:
    lea rdi, [rel recv_buf]
    xor rax, rax
    mov rcx, 64
    rep stosq
    
.read_from_server:
    ; Daten vom Server lesen
    mov rax, SYS_READ
    mov rdi, [server_fd]              ; Socket-FD
    lea rsi, [rel recv_buf]     ; Buffer für Daten
    mov rdx, 2                  ; Type + Leangth
    syscall
    
    cmp rax, 2
    jl .read_from_server
    
    mov rax, SYS_READ
    mov rdi, [server_fd]
    lea rsi, [rel recv_buf+2]
    movzx edx, byte [rel recv_buf + 1]
    syscall
    
    mov r13, rax ; Payload
    
    cmp byte [rel recv_buf], 'B' ; B = Board
    je .print_board
    cmp byte [rel recv_buf], 'T' ; T = Turn
    je .handle_turn
    cmp byte [rel recv_buf], 'E' ; E = Error / invalid move
    je .handle_error
    cmp byte [rel recv_buf], 'W' ; W = Win
    je .handle_win
    cmp byte [rel recv_buf], 'D' ; D = Draw
    je .handle_draw

    test rax, rax
    jle .exit

    jmp .loop

.print_board:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf+2]
    mov rdx, r13   
    syscall
    jmp .loop
    
.handle_turn:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf+2]
    mov rdx, r13           
    syscall
    jmp .player_input

.handle_error:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf+2]
    mov rdx, r13
    syscall
    jmp .player_input

.handle_win:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf+2]
    mov rdx, r13
    syscall
    jmp .exit

.handle_draw:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf+2]
    mov rdx, r13
    syscall
    jmp .exit

.player_input:
    mov byte [tx_header], 'M'        ; M = Move
.read_input:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel msg_prompt]
    mov rdx, msg_prompt_len
    syscall

    mov rax, SYS_READ
    mov rdi, STDIN
    lea rsi, [rel input_buf]
    mov rdx, 4
    syscall
    cmp rax, 2
    jb .read_input

    movzx eax, byte [input_buf]
    cmp al, 'a'
    jb .check_row_upper
    cmp al, 'c'
    ja .check_row_upper
    sub al, 32
    mov [input_buf], al
.check_row_upper:
    mov al, [input_buf]
    cmp al, 'A'
    jb .read_input
    cmp al, 'C'
    ja .read_input

    mov bl, [input_buf+1]
    cmp bl, 10
    jne .check_digit
    mov bl, [input_buf+2]
.check_digit:
    cmp bl, '1'
    jb .read_input
    cmp bl, '3'
    ja .read_input
    mov [input_buf+1], bl

    mov byte [tx_header + 1], msg_test_len

    ; --- HEADER ---
    mov rax, SYS_WRITE
    mov rdi, [server_fd]
    lea rsi, [rel tx_header]
    mov rdx, 2     
    syscall
    
    ; --- PAYLOAD ---
    mov rax, SYS_WRITE
    mov rdi, [server_fd]
    lea rsi, [rel input_buf]
    mov rdx, msg_test_len
    syscall
    
    jmp .loop
.exit:
    mov rax, SYS_EXIT
    xor rdi, rdi
    syscall
