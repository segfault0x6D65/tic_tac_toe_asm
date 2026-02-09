
BITS 64

; ───── Syscall numbers ──────────────────────────────
%define SYS_SOCKET   41
%define SYS_BIND     49
%define SYS_LISTEN   50
%define SYS_ACCEPT   43
%define SYS_WRITE    1
%define SYS_CLOSE    3
%define SYS_EXIT     60
%define SYS_READ     0

; ───── Constants ────────────────────────────────────
%define AF_INET      2
%define SOCK_STREAM  1
%define STDOUT       1
%define MAX_PLAYERS  2
%define PLAYER1_IDX  0 
%define PLAYER2_IDX  1
%define HEADER_SIZE  2

; ───── Data section ─────────────────────────────────
section .data

msg_welcome:     db "Welcome to the ASM TCP Server!",10,10,0
msg_welcome_len: equ $ - msg_welcome

msg_sock_ok:     db "socket OK",10
msg_sock_ok_len: equ $ - msg_sock_ok
msg_bind_ok:     db "bind OK",10
msg_bind_ok_len: equ $ - msg_bind_ok
msg_listen_ok:   db "listen OK, waiting...",10
msg_listen_ok_len: equ $ - msg_listen_ok
msg_client:      db "Client connected!",10
msg_client_len:  equ $ - msg_client
msg_error:       db "Accept error!",10
msg_error_len:   equ $ - msg_error

msg_start:       db "Tic Tac Toe starts",10,0
msg_start_len:   equ $ - msg_start
msg_turn:        db "Your turn!",10
msg_turn_len:    equ $ - msg_turn

msg_refresh:     db "Refresh", 10
msg_refresh_len: equ $ - msg_refresh

msg_send_header: db "Header sent", 10
msg_send_header_len: equ $ - msg_send_header

msg_invalid:     db "Ungueltiger Zug! Bitte erneut.",10
msg_invalid_len: equ $ - msg_invalid
msg_win_x:       db "Spieler X gewinnt!",10
msg_win_x_len:   equ $ - msg_win_x
msg_win_o:       db "Spieler O gewinnt!",10
msg_win_o_len:   equ $ - msg_win_o
msg_draw:        db "Unentschieden!",10
msg_draw_len:    equ $ - msg_draw

board_offsets: db 39, 43, 47, 73, 77, 81, 107, 111, 115
; Board (nur für Server-Terminal)
board:
    db "     1   2   3  ",10
    db "   +---+---+---+",10
    db "A  |   |   |   |",10
    db "   +---+---+---+",10
    db "B  |   |   |   |",10
    db "   +---+---+---+",10
    db "C  |   |   |   |",10
    db "   +---+---+---+",10
    db 0
board_size: equ $ - board

; sockaddr_in (16 bytes)
addr_struct:
    dw AF_INET
    dw 0x901F          ; Port 8080 (0x1F90 little endian)
    dd 0               ; INADDR_ANY
    times 8 db 0       ; sin_zero[8]
addr_struct_size: equ $ - addr_struct


; ───── BSS section ──────────────────────────────────
section .bss
server_fd:  resq 1
turn_count: resb 1
recv_buf:  resq 32
players_fd: resq MAX_PLAYERS
player_count: resd 1
tx_header: resb 2
board_state: resb 9
cur_player: resb 1

; ───── Code section ─────────────────────────────────
section .text
global _start

; ───── Main program ─────────────────────────────────
_start:
    mov byte [cur_player], 0
    mov dword [player_count], 0
    mov byte [turn_count], 0
    call print_welcome
    call print_board

lea rdi, [rel board_state]  ; Startadresse
mov rcx, 9                  ; 9 Felder

.fill_board_state:
    mov byte [rdi], ' '         ; aktuelles Feld leeren
    inc rdi                     ; nächstes Feld
    loop .fill_board_state      ; RCX--, solange >0

.init_socket:
    call create_socket
    call bind_socket
    call listen_socket
    
.accept_loop:
    mov eax, [player_count]
    cmp eax, MAX_PLAYERS
    je .continue_game
    
    mov rax, SYS_ACCEPT
    mov rdi, [server_fd]
    xor rsi, rsi
    xor rdx, rdx
    syscall
    test rax, rax
    jl accept_fail
    
    mov rbx, rax
    mov eax, [player_count]
    mov qword [players_fd + rax*8], rbx
    mov rsi, msg_client
    mov rdx, msg_client_len
    call print_msg
    inc dword [player_count]
    jmp .accept_loop


.continue_game:
    call start_game
    call exit_program
    
    
; ───── Start Game ────────────────────────────────
start_game:
    mov rsi, msg_start
    mov rdx, msg_start_len
    call print_msg
    call print_board

    call send_board_all

.loop_turn:
    inc byte [turn_count]
    
    ; --- Decide Players Turn ---
    mov al, [cur_player]
    test al, al
    jz .p1_turn
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    jmp .send_turn

.p1_turn:
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
.send_turn:
     ; --- HEADER PLAYER ---
    mov byte [tx_header], 'T'
    mov byte [tx_header + 1], msg_turn_len
    mov rax, SYS_WRITE
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall

    mov rax, SYS_WRITE
    lea rsi, [rel msg_turn]
    mov rdx, msg_turn_len
    syscall

.read_from_client:
    mov rax, SYS_READ         
    lea rsi, [rel recv_buf] 
    mov rdx, 2 
    syscall
    
    cmp rax, 2
    jl .read_from_client
    mov rax, SYS_READ
    lea rsi, [rel recv_buf+2] ; Dest
    movzx edx, byte [rel recv_buf + 1] ; Length
    syscall 
    
    cmp byte [rel recv_buf], 'M'
    jne .read_from_client

.update_board:
    ; ASCII -> Index
    movzx eax, byte [rel recv_buf + 2]
    sub eax, 'A'
    cmp eax, 2
    ja .invalid_move
    movzx edx, byte [rel recv_buf + 3]
    sub edx, '1'
    cmp edx, 2
    ja .invalid_move
    mov ecx, eax
    imul ecx, 3
    add ecx, edx
    mov r8d, ecx
    lea r9, [rel board_state]
    mov bl, [r9 + r8]
    cmp bl, ' '
    jne .invalid_move

    ; Debug-Ausgabe des Zuges auf dem Server
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel recv_buf + 2]
    mov rdx, 2
    syscall
    
    mov dl, 'X'
    cmp byte [cur_player], 0
    je .apply_symbol
    mov dl, 'O'
   
.apply_symbol:
    mov byte [r9 + r8], dl
    lea rcx, [rel board_offsets]
    movzx ebx, byte [rcx + r8]
    lea rdx, [rel board]
    mov al, [r9 + r8]
    mov byte [rdx + rbx], al
    call print_board
    call send_board_all
    call check_winner
    cmp al, 0
    je .change_player
    cmp al, 'D'
    je .handle_draw
    cmp al, 'X'
    je .handle_win_x
    cmp al, 'O'
    je .handle_win_o
    jmp .change_player

.invalid_move:
    mov byte [tx_header], 'E'
    mov byte [tx_header + 1], msg_invalid_len
    mov rax, SYS_WRITE
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    lea rsi, [rel msg_invalid]
    mov rdx, msg_invalid_len
    syscall
    jmp .read_from_client

.handle_win_x:
    mov byte [tx_header], 'W'
    mov byte [tx_header + 1], msg_win_x_len

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel msg_win_x]
    mov rdx, msg_win_x_len
    syscall

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel msg_win_x]
    mov rdx, msg_win_x_len
    syscall

    call exit_program

.handle_win_o:
    mov byte [tx_header], 'W'
    mov byte [tx_header + 1], msg_win_o_len

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel msg_win_o]
    mov rdx, msg_win_o_len
    syscall

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel msg_win_o]
    mov rdx, msg_win_o_len
    syscall

    call exit_program

.handle_draw:
    mov byte [tx_header], 'D'
    mov byte [tx_header + 1], msg_draw_len

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel msg_draw]
    mov rdx, msg_draw_len
    syscall

    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel msg_draw]
    mov rdx, msg_draw_len
    syscall

    call exit_program

.change_player:
    mov al, [cur_player]
    xor al, 1
    mov [cur_player], al

.next_turn:
    jmp .loop_turn

; ───── GAME LOOP ROUTINES ─────────────
send_board_all:   
    
    mov byte [tx_header], 'B'
    mov byte [tx_header + 1], board_size
    
    ; --- HEADER PLAYER 1 ---
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    cmp rax, 0
    jle exit_program
    
    ; --- DEBUG MESSAGE ---
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel msg_send_header]
    mov rdx, msg_send_header_len
    syscall
    
    ;--- SEND BOARD ---
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER1_IDX*8]
    lea rsi, [rel board]
    mov rdx, board_size
    syscall
    
    
    ; --- HEADER PLAYER 2 ---
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel tx_header]
    mov rdx, HEADER_SIZE
    syscall
    
    ; --- DEBUG MESSAGE ---
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    lea rsi, [rel msg_send_header]
    mov rdx, msg_send_header_len
    syscall
    
    ;--- SEND BOARD ---
    mov rax, SYS_WRITE
    mov rdi, qword [players_fd + PLAYER2_IDX*8]
    lea rsi, [rel board]
    mov rdx, board_size
    syscall
    
    cmp rax, 0
    jle exit_program
    
    ret
 
check_winner:
    push rbx
    push rcx
    push rdx
    lea rbx, [rel board_state]
    xor eax, eax
    xor edx, edx                ; row index

.cw_rows:
    mov cl, [rbx + rdx]
    cmp cl, ' '
    je .cw_next_row
    mov ch, [rbx + rdx + 1]
    cmp cl, ch
    jne .cw_next_row
    mov ch, [rbx + rdx + 2]
    cmp cl, ch
    jne .cw_next_row
    mov al, cl
    jmp .cw_done

.cw_next_row:
    add edx, 3
    cmp edx, 9
    jl .cw_rows

    xor edx, edx                ; column index
.cw_cols:
    mov cl, [rbx + rdx]
    cmp cl, ' '
    je .cw_next_col
    mov ch, [rbx + rdx + 3]
    cmp cl, ch
    jne .cw_next_col
    mov ch, [rbx + rdx + 6]
    cmp cl, ch
    jne .cw_next_col
    mov al, cl
    jmp .cw_done

.cw_next_col:
    inc edx
    cmp edx, 3
    jl .cw_cols

    mov cl, [rbx]
    cmp cl, ' '
    je .cw_diag2
    mov ch, [rbx + 4]
    cmp cl, ch
    jne .cw_diag2
    mov ch, [rbx + 8]
    cmp cl, ch
    jne .cw_diag2
    mov al, cl
    jmp .cw_done

.cw_diag2:
    mov cl, [rbx + 2]
    cmp cl, ' '
    je .cw_check_draw
    mov ch, [rbx + 4]
    cmp cl, ch
    jne .cw_check_draw
    mov ch, [rbx + 6]
    cmp cl, ch
    jne .cw_check_draw
    mov al, cl
    jmp .cw_done

.cw_check_draw:
    mov rcx, 9
    lea rdx, [rel board_state]
.cw_draw_loop:
    mov bl, [rdx]
    cmp bl, ' '
    je .cw_no_result
    inc rdx
    loop .cw_draw_loop
    mov al, 'D'
    jmp .cw_done

.cw_no_result:
    xor eax, eax

.cw_done:
    pop rdx
    pop rcx
    pop rbx
    ret
     
; ───── Utility: Print message to STDOUT ─────────────
print_msg:
    push rdi
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    syscall
    pop rdi
    ret


; ───── Print welcome message ────────────────────────
print_welcome:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    mov rsi, msg_welcome
    mov rdx, msg_welcome_len
    syscall
    ret


; ───── Print Tic-Tac-Toe board ──────────────────────
print_board:
    mov rax, SYS_WRITE
    mov rdi, STDOUT
    mov rsi, board
    mov rdx, board_size
    syscall
    ret


; ───── Socket setup ─────────────────────────────────
create_socket:
    mov rax, SYS_SOCKET
    mov rdi, AF_INET
    mov rsi, SOCK_STREAM
    mov rdx, 0
    syscall
    cmp rax, 0
    jl exit_program
    mov [server_fd], rax
    mov rsi, msg_sock_ok
    mov rdx, msg_sock_ok_len
    call print_msg
    ret

bind_socket:
    mov rax, SYS_BIND
    mov rdi, [server_fd]
    mov rsi, addr_struct
    mov rdx, addr_struct_size
    syscall
    cmp rax, 0
    jl exit_program
    mov rsi, msg_bind_ok
    mov rdx, msg_bind_ok_len
    call print_msg
    ret

listen_socket:
    mov rax, SYS_LISTEN
    mov rdi, [server_fd]
    mov rsi, 5
    syscall
    cmp rax, 0
    jl exit_program
    mov rsi, msg_listen_ok
    mov rdx, msg_listen_ok_len
    call print_msg
    ret

accept_fail:
    mov rsi, msg_error
    mov rdx, msg_error_len
    call print_msg
    jmp exit_program



; ───── Exit cleanly ─────────────────────────────────
exit_program:
    mov rax, SYS_EXIT
    xor rdi, rdi
    syscall
