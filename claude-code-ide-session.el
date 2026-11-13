;;; claude-code-ide-session.el --- Session core for Claude Code IDE  -*- lexical-binding: t; -*-

;; Copyright (C) 2025 Yoav Orot
;; Copyright (C) 2026 Yu-Fu Fu

;; Author: Yoav Orot
;; Maintainer: Yu-Fu Fu <yufu@yfu.tw>
;; Keywords: ai, claude, sessions, terminal

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;;; Commentary:

;; Package-owned session support for Claude Code IDE.
;; This module owns the Session minor mode, Session buffer detection,
;; Ghostel input, and buffer-local Session hooks.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

;; External declarations shared with the main package.
(defvar ghostel-enable-url-detection)
(defvar ghostel-enable-file-detection)
(defvar ghostel--process)
(defvar ghostel-mode-hook)
(defvar ghostel-module-auto-install)


(declare-function ghostel-mode "ghostel" ())
(declare-function ghostel-create "ghostel" (&optional name display identity))
(declare-function ghostel--send-string "ghostel" (string))
(declare-function ghostel-paste-string "ghostel" (string))
(declare-function ghostel-send-C-c "ghostel" ())
(declare-function ghostel-send-C-g "ghostel" ())
(declare-function ghostel-yank "ghostel" ())
(declare-function ghostel-paste-events-supported-p "ghostel" (&optional buffer))
(declare-function ghostel-paste-clipboard "ghostel" (&optional buffer))

(declare-function ghostel--on-user-input "ghostel" ())
(declare-function with-editor-mode "with-editor" (&optional arg))
(declare-function claude-code-ide-remote-project-open-file
                  "claude-code-ide-remote-project" (host path callback))
(declare-function claude-code-ide-remote-project-target-available-p
                  "claude-code-ide-remote-project" ())
(defvar ghostel-eval-cmds)
(defvar claude-code-ide-remote-hosts)

(declare-function claude-code-ide--current-cli-type "claude-code-ide" ())
(declare-function claude-code-ide--session-for-buffer "claude-code-ide" (&optional buffer))
(declare-function claude-code-ide-session-host "claude-code-ide" (session))
(declare-function claude-code-ide-session-directory "claude-code-ide" (session))
(declare-function claude-code-ide-session-zmx-name "claude-code-ide" (session))
(declare-function claude-code-ide-session-process "claude-code-ide" (session))
(declare-function claude-code-ide-zmx--require-input-leader
                  "claude-code-ide-zmx" (host name marker))
(declare-function claude-code-ide-session-idle-record-activity
                  "claude-code-ide-session-idle" (&optional buffer))
(declare-function claude-code-ide--touch-session-for-buffer
                  "claude-code-ide" (&optional buffer))
(declare-function claude-code-ide--format-insertion "claude-code-ide" (body))
(declare-function claude-code-ide-session-cli-type "claude-code-ide" (session))
(declare-function claude-code-ide-zmx--valid-name-p "claude-code-ide-zmx" (name))
(declare-function claude-code-ide--adopt-spawned-session "claude-code-ide"
                  (host name &optional on-done parent))

(defgroup claude-code-ide-session nil
  "Session support for Claude Code IDE."
  :group 'claude-code-ide
  :prefix "claude-code-ide-session-")

(defun claude-code-ide-session--default-command-reader (_buffer)
  "Read a command string for the current session buffer."
  (read-string "Claude command: "))

(defun claude-code-ide-session--default-file-reference-reader (_buffer)
  "Read a file reference string for the current session buffer."
  (read-file-name "File reference: " nil nil t))

(defcustom claude-code-ide-session-command-reader-function
  #'claude-code-ide-session--default-command-reader
  "Function used by `claude-code-ide-session-insert-command'.

The function is called with the current session buffer and must
return the string to insert."
  :type 'function
  :group 'claude-code-ide-session)

(defcustom claude-code-ide-session-file-reference-reader-function
  #'claude-code-ide-session--default-file-reference-reader
  "Function used by `claude-code-ide-session-insert-file-reference'.

The function is called with the current session buffer and must
return the string to insert."
  :type 'function
  :group 'claude-code-ide-session)

(defcustom claude-code-ide-session-buffer-predicate-functions
  '(claude-code-ide-session--default-reader)
  "Predicate functions used to recognize Claude Code session buffers."
  :type '(repeat function)
  :group 'claude-code-ide-session)

(defvar claude-code-ide-session-setup-hook nil
  "Hook run after a Claude Code session buffer has been configured.")

(defvar claude-code-ide-session-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'claude-code-ide-session-send-interrupt)
    (define-key map (kbd "s-v") #'claude-code-ide-session-paste-clipboard)
    (define-key map (kbd "H-v") #'claude-code-ide-session-paste-clipboard)
    map)
  "Keymap for `claude-code-ide-session-mode'.")

(defvar claude-code-ide-session--emulation-mode-map-alist
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "s-v") #'claude-code-ide-session-paste-clipboard)
    (define-key map (kbd "H-v") #'claude-code-ide-session-paste-clipboard)
    `((claude-code-ide-session-mode . ,map)))
  "Emulation map that gives session paste keys precedence over terminal maps.")

(defvar-local claude-code-ide-session--configured-p nil
  "Non-nil when the current session buffer has been configured.")


(defun claude-code-ide-session--default-reader (buffer)
  "Return non-nil when BUFFER has the standard Claude Code session name."
  (when-let* ((name (if (stringp buffer) buffer (buffer-name buffer))))
    (string-prefix-p "*claude-code[" name)))

(defun claude-code-ide-session-buffer-p (buffer)
  "Return non-nil when BUFFER belongs to a Claude Code session."
  (cl-some (lambda (reader)
             (when (functionp reader)
               (funcall reader buffer)))
           claude-code-ide-session-buffer-predicate-functions))

(defalias 'claude-code-ide--session-buffer-p #'claude-code-ide-session-buffer-p)


(defun claude-code-ide-session--ensure-ghostel ()
  "Check Ghostel and its native support without installing software."
  (let ((ghostel-module-auto-install nil))
    (unless (condition-case err
                (require 'ghostel nil t)
              (error
               (user-error "Cannot load Ghostel: %s. Check its installation"
                           (error-message-string err))))
      (user-error "Install Ghostel before starting a terminal"))
    (unless (fboundp 'ghostel--new)
      (user-error "Ghostel native support is unavailable. Install its native module before starting a terminal"))))

(defun claude-code-ide-session--ensure-ghostel-buffer ()
  "Reject terminal operations outside actual Ghostel mode."
  (unless (derived-mode-p 'ghostel-mode)
    (user-error "This command needs a Ghostel terminal. After an upgrade, restart Emacs and open a new Session")))

(defun claude-code-ide-session--live-ghostel-process-p (buffer process)
  "Return non-nil when PROCESS is BUFFER's own live Ghostel process."
  (and (buffer-live-p buffer)
       (with-current-buffer buffer (derived-mode-p 'ghostel-mode))
       (processp process)
       (process-live-p process)
       (eq (process-buffer process) buffer)))

(defun claude-code-ide-session--companion-shell-live-p (buffer)
  "Return non-nil when BUFFER has its own live Ghostel process."
  (and (buffer-live-p buffer)
       (local-variable-p 'ghostel--process buffer)
       (claude-code-ide-session--live-ghostel-process-p
        buffer (buffer-local-value 'ghostel--process buffer))))

(defun claude-code-ide-session--create-companion-shell (directory name)
  "Start an ordinary Ghostel shell in DIRECTORY with a unique NAME."
  (unless (and (stringp directory)
               (file-name-absolute-p directory)
               (file-accessible-directory-p directory))
    (user-error "Session directory is not accessible: %s" directory))
  (let ((ghostel-module-auto-install nil))
    (claude-code-ide-session--ensure-ghostel)
    (let* ((default-directory (file-name-as-directory directory))
           buffer
           (ghostel-mode-hook
            (cons (lambda () (unless buffer (setq buffer (current-buffer))))
                  ghostel-mode-hook)))
      (condition-case err
          (let ((created (ghostel-create (generate-new-buffer-name name) nil)))
            (unless (claude-code-ide-session--companion-shell-live-p created)
              (user-error "Ghostel did not start a live shell"))
            created)
        ((error quit)
         (when (buffer-live-p buffer)
           (if (process-live-p (get-buffer-process buffer))
               (message "Shell startup stopped. The live shell remains in %s" (buffer-name buffer))
             (kill-buffer buffer)))
         (signal (car err) (cdr err)))))))


(defun claude-code-ide-session--configure-ghostel-buffer ()
  "Configure ghostel for Claude Code session buffers."
  (claude-code-ide-session--ensure-ghostel-buffer)
  (setq-local cursor-in-non-selected-windows nil)
  (setq-local blink-cursor-mode nil)
  (setq-local cursor-type nil)
  (setq-local ghostel-enable-url-detection nil)
  (setq-local ghostel-enable-file-detection nil)
  (when (featurep 'hl-line)
    (hl-line-mode -1))
  (face-remap-add-relative 'nobreak-space :inherit 'default))

(defun claude-code-ide-session-setup-buffer ()
  "Apply package-owned session configuration to the current buffer."
  (when (and (derived-mode-p 'ghostel-mode)
             (claude-code-ide-session-buffer-p (current-buffer)))
    (unless claude-code-ide-session--configured-p
      (setq claude-code-ide-session--configured-p t)
      (claude-code-ide-session--configure-ghostel-buffer)
      (claude-code-ide-session-setup-terminal-keybindings)
      (run-hooks 'claude-code-ide-session-setup-hook))))

(define-minor-mode claude-code-ide-session-mode
  "Minor mode for Claude Code session buffers."
  :lighter " CC-Session"
  :keymap claude-code-ide-session-mode-map
  (when (and claude-code-ide-session-mode
             (not (derived-mode-p 'ghostel-mode)))
    (setq claude-code-ide-session-mode nil)
    (claude-code-ide-session--ensure-ghostel-buffer))
  (if claude-code-ide-session-mode
      (progn
        (unless (memq 'claude-code-ide-session--emulation-mode-map-alist
                      emulation-mode-map-alists)
          (setq-local emulation-mode-map-alists
                      (cons 'claude-code-ide-session--emulation-mode-map-alist
                            emulation-mode-map-alists)))
        (claude-code-ide-session-setup-buffer)
        (add-hook 'post-command-hook
                  #'claude-code-ide-session--touch-current-session nil t))
    (remove-hook 'post-command-hook
                 #'claude-code-ide-session--touch-current-session t)
    (setq-local emulation-mode-map-alists
                (delq 'claude-code-ide-session--emulation-mode-map-alist
                      emulation-mode-map-alists))
    (setq claude-code-ide-session--configured-p nil)))

(defun claude-code-ide--maybe-enable-session-mode ()
  "Enable session mode in the current buffer when it is package-owned."
  (when (and (derived-mode-p 'ghostel-mode)
             (claude-code-ide-session-buffer-p (current-buffer)))
    (claude-code-ide-session-mode 1)))

(defalias 'claude-code-ide-session--maybe-enable
  #'claude-code-ide--maybe-enable-session-mode)

(defun claude-code-ide-session--ensure-session-buffer ()
  "Signal an error unless this is a Ghostel Session buffer."
  (claude-code-ide-session--ensure-ghostel-buffer)
  (unless (claude-code-ide-session-buffer-p (current-buffer))
    (user-error "This command only applies to Claude Code session buffers")))

(defun claude-code-ide-session--read-command ()
  "Read a command string for the current session buffer."
  (funcall claude-code-ide-session-command-reader-function
           (current-buffer)))

(defun claude-code-ide-session--read-file-reference ()
  "Read a file reference string for the current session buffer."
  (funcall claude-code-ide-session-file-reference-reader-function
           (current-buffer)))

(defun claude-code-ide-session--touch-current-session ()
  "Make the current terminal's exact live session preferred."
  (when (claude-code-ide-session-buffer-p (current-buffer))
    (when (fboundp 'claude-code-ide--touch-session-for-buffer)
      (claude-code-ide--touch-session-for-buffer (current-buffer)))))

(defun claude-code-ide-session--record-activity ()
  "Record shared idle activity after a package-owned input action."
  (when (claude-code-ide-session-buffer-p (current-buffer))
    (claude-code-ide-session--touch-current-session)
    (claude-code-ide-session-idle-record-activity)))

(defun claude-code-ide-session-send-omp-packet (kind value)
  "Send an Oh My Pi `pi:KIND;VALUE' APC packet to the current session buffer.

KIND is \"prompt\" (set the leading slash command), \"keyword\"
(insert a standalone magic keyword at the cursor), or \"action\"
(run a named omp action such as \"fork-spawn\")."
  (claude-code-ide-session-send-string
   (concat "\e_pi:" kind ";" value "\e\\")))

(defun claude-code-ide-session-insert-command (&optional command in-place)
  "Insert COMMAND into the current Claude Code session buffer.

When COMMAND is nil, use
`claude-code-ide-session-command-reader-function'.  For Oh My Pi, a
bare `/name' sets the prompt's slash command and a bare word inserts
a magic keyword, both through `pi:' APC packets instead of a paste.

With IN-PLACE non-nil, interactively a prefix argument, paste COMMAND
at the cursor instead.  The paste keeps a leading space unless the
cursor already follows whitespace, and always adds a trailing space."
  (interactive (list nil current-prefix-arg))
  (claude-code-ide-session--ensure-session-buffer)
  (let ((text (or command (claude-code-ide-session--read-command))))
    (unless (string-empty-p text)
      (cond
       (in-place
        (claude-code-ide-session-send-string
         (claude-code-ide--format-insertion (string-trim text)) t))
       ((not (eq (claude-code-ide--current-cli-type) 'omp))
        (claude-code-ide-session-send-string text t))
       ((string-match "\\`/\\([^[:space:]/[:cntrl:]]+\\)[[:space:]]*\\'" text)
        (claude-code-ide-session-send-omp-packet "prompt" (match-string 1 text)))
       ((string-match "\\`\\([^[:space:]/[:cntrl:]]+\\)[[:space:]]*\\'" text)
        (claude-code-ide-session-send-omp-packet "keyword" (match-string 1 text)))
       (t
        (claude-code-ide-session-send-string text t))))))

(defun claude-code-ide-session-insert-file-reference (&optional reference)
  "Insert REFERENCE into the current Claude Code session buffer.

When REFERENCE is nil, use
`claude-code-ide-session-file-reference-reader-function'."
  (interactive)
  (claude-code-ide-session--ensure-session-buffer)
  (let ((text (or reference (claude-code-ide-session--read-file-reference))))
    (unless (string-empty-p text)
      (claude-code-ide-session-send-string text t))))

(defun claude-code-ide-session-send-string (string &optional paste)
  "Send STRING to the current Ghostel terminal.
Use paste input when PASTE is non-nil."
  (claude-code-ide-session--ensure-ghostel-buffer)
  (prog1
      (if paste
          (ghostel-paste-string string)
        (ghostel--send-string string))
    (claude-code-ide-session--record-activity)))

(defun claude-code-ide-session--clipboard-image-p (&optional require-data)
  "Return non-nil when the GUI clipboard advertises an image target.
When REQUIRE-DATA is non-nil, refuse unavailable or empty clipboard data."
  (let ((targets
         (condition-case nil
             (gui-get-selection 'CLIPBOARD 'TARGETS)
           (error
            (when require-data
              (user-error "The GUI clipboard is unavailable. Copy an image in a graphical session before another paste"))))))
    (when (and require-data
               (not (and (or (listp targets) (vectorp targets))
                         (cl-some
                          (lambda (target)
                            (and (or (symbolp target) (stringp target))
                                 (not (member target
                                              '(nil "" TARGETS "TARGETS"
                                                    TIMESTAMP "TIMESTAMP"
                                                    MULTIPLE "MULTIPLE"
                                                    SAVE_TARGETS "SAVE_TARGETS")))))
                          targets))))
      (if (display-graphic-p)
          (user-error "The clipboard has no usable data. Copy an image or text before another paste")
        (user-error "The GUI clipboard is unavailable. Copy an image in a graphical session before another paste")))
    (and (or (listp targets) (vectorp targets))
         (cl-some
          (lambda (target)
            (when (symbolp target)
              (setq target (symbol-name target)))
            (and (stringp target)
                 (let ((name (downcase target)))
                   (or (string-prefix-p "image/" name)
                       (member name '("png" "jpeg" "jpg" "gif" "tiff"
                                      "webp" "bmp" "public.png"
                                      "public.jpeg" "public.jpg"
                                      "public.gif" "public.tiff"
                                      "public.webp" "public.bmp"
                                      "bitmap" "dib" "dibv5"))))))
          targets))))

(defconst claude-code-ide-session--paste-event-clis '(omp)
  "CLIs with the verified terminal clipboard receiver.")

(defvar-local claude-code-ide-session--paste-preflight nil
  "Non-nil while this Session command checks the clipboard and input owner.")

(defun claude-code-ide-session-paste-clipboard ()
  "Paste the clipboard into this Session.
Use terminal image delivery for remote OMP.  Keep local image and text routes."
  (interactive)
  (claude-code-ide-session--ensure-ghostel-buffer)
  (let* ((buffer (current-buffer))
         (session (claude-code-ide--session-for-buffer))
         (host (and session (claude-code-ide-session-host session)))
         (directory (and session (claude-code-ide-session-directory session)))
         (name (and session (claude-code-ide-session-zmx-name session)))
         (process (and (boundp 'ghostel--process) ghostel--process))
         (marker (and (processp process) (process-get process 'cci-zmx-client)))
         (cli-type (claude-code-ide--current-cli-type))
         (remote-image-cli
          (and host (memq cli-type claude-code-ide-session--paste-event-clis))))
    (when remote-image-cli
      (when claude-code-ide-session--paste-preflight
        (user-error "An image paste check is already active. Wait for its outcome before another paste"))
      (setq claude-code-ide-session--paste-preflight t))
    (unwind-protect
        (cl-labels
            ((same-attachment-p
               ()
               (and (buffer-live-p buffer)
                    (eq buffer (current-buffer))
                    (eq session (claude-code-ide--session-for-buffer buffer))
                    (equal host (claude-code-ide-session-host session))
                    (equal directory (claude-code-ide-session-directory session))
                    (equal name (claude-code-ide-session-zmx-name session))
                    (eq process (claude-code-ide-session-process session))
                    (eq process (and (boundp 'ghostel--process) ghostel--process))
                    (process-live-p process)
                    (equal marker (process-get process 'cci-zmx-client))
                    (eq cli-type (claude-code-ide--current-cli-type)))))
          (let ((image (save-current-buffer
                         (claude-code-ide-session--clipboard-image-p remote-image-cli))))
            (cond
             ((and image remote-image-cli)
              (unless (same-attachment-p)
                (user-error "The Session attachment changed. Select the intended Session before another image paste"))
              (unless (and (fboundp 'ghostel-paste-events-supported-p)
                           (fboundp 'ghostel-paste-clipboard)
                           (save-current-buffer
                             (ghostel-paste-events-supported-p buffer)))
                (user-error "This Ghostel build cannot deliver clipboard images. Use a local Session or install native paste support"))
              (save-current-buffer
                (claude-code-ide-zmx--require-input-leader host name marker))
              (unless (same-attachment-p)
                (user-error "The Session attachment changed. Select the intended Session before another image paste"))
              (when (ghostel-paste-clipboard buffer)
                (claude-code-ide-session--record-activity)))
             ((and image (memq cli-type '(claude codex omp)))
              (claude-code-ide-session-send-string "\026"))
             (t (ghostel-yank)))))
      (when (and remote-image-cli (buffer-live-p buffer))
        (with-current-buffer buffer
          (setq claude-code-ide-session--paste-preflight nil))))))

(defun claude-code-ide-session-send-escape ()
  "Send Escape to the terminal in the current Session buffer."
  (claude-code-ide-session-send-string "\e"))

(defun claude-code-ide-session-send-return ()
  "Send Return to the terminal in the current Session buffer."
  (claude-code-ide-session-send-string "\r"))

(defun claude-code-ide-session-send-interrupt ()
  "Send an interrupt to the terminal in the current Session buffer."
  (interactive)
  (claude-code-ide-session--ensure-session-buffer)
  (prog1 (ghostel-send-C-c)
    (claude-code-ide-session--record-activity)))

;;; Editor handoff (Oh My Pi)

(defvar claude-code-ide-session--editor-nonce nil
  "Per-client random nonce that marks this Emacs's editor keystrokes.")

(defvar claude-code-ide-session--editor-requests nil
  "Accepted editor requests awaiting an answer, as (REQUEST-ID . SESSION-BUFFER).
Each prompt buffer answers only its own request, so a prompt that never
answers blocks no later request.")

(defvar claude-code-ide-session--editor-window nil
  "Session buffer and window that last received an editor key, as a cons.
The prompt of that Session opens in that window, so a binding that
selects another window first opens the prompt there.  A request from
another Session keeps its own window.")

(defun claude-code-ide-session--editor-nonce ()
  "Return this client's editor nonce, creating it once."
  (or claude-code-ide-session--editor-nonce
      (setq claude-code-ide-session--editor-nonce
            (format "%x%x" (random most-positive-fixnum) (emacs-pid)))))

(defun claude-code-ide-session--shadowed-binding (key)
  "Return KEY's binding with the package emulation map removed."
  (let ((emulation-mode-map-alists
         (delq 'claude-code-ide-session--emulation-mode-map-alist
               (copy-sequence emulation-mode-map-alists))))
    (key-binding key t)))

(defun claude-code-ide-session--editor-handoff-p (binding)
  "Return non-nil when BINDING is raw terminal input in an Oh My Pi Session."
  (and (memq binding '(ghostel-send-C-g ghostel--send-event))
       (claude-code-ide-session-buffer-p (current-buffer))
       (eq (claude-code-ide--current-cli-type) 'omp)))

(defun claude-code-ide-session-send-control-g ()
  "Send C-g to the terminal in the current Session buffer.
In an Oh My Pi Session the key carries this client's editor nonce, so
a prompt buffer the Agent opens lands in this Emacs, in the window this
key was pressed in.  The key goes as the kitty CSI-u sequence: zmx
forwards a non-leader client's write only when it holds a printable,
CR, or a CSI key, and a raw BEL is neither.  The Agent accepts CSI-u
ctrl+g in legacy mode too."
  (interactive)
  (claude-code-ide-session--ensure-session-buffer)
  (if (eq (claude-code-ide--current-cli-type) 'omp)
      (progn
        (setq quit-flag nil)
        (deactivate-mark)
        (setq claude-code-ide-session--editor-window
              (cons (current-buffer) (selected-window)))
        (claude-code-ide-session-send-string
         (concat "\e_pi:editor-open;" (claude-code-ide-session--editor-nonce)
                 "\e\\\e[103;5u")))
    (prog1 (ghostel-send-C-g)
      (claude-code-ide-session--record-activity))))

(defun claude-code-ide-session-send-control-g-marked ()
  "Send C-g through `claude-code-ide-session-send-control-g'.
Fall through to the shadowed binding outside terminal-input mode or
outside an Oh My Pi Session.  The shadowed binding receives the prefix
argument, so a binding that acts on it still does."
  (interactive)
  (let ((binding (claude-code-ide-session--shadowed-binding (kbd "C-g"))))
    (if (claude-code-ide-session--editor-handoff-p binding)
        (claude-code-ide-session-send-control-g)
      (when binding (call-interactively binding)))))

(defun claude-code-ide-session-send-return-marked ()
  "Send Return to the terminal, marked with this client's editor nonce.
Fall through to the shadowed binding outside terminal-input mode or
outside an Oh My Pi Session.  Like C-g, the key records its window for
the prompt buffer the Agent may open in answer."
  (interactive)
  (let ((binding (claude-code-ide-session--shadowed-binding (kbd "RET"))))
    (if (claude-code-ide-session--editor-handoff-p binding)
        (progn
          (ghostel--on-user-input)
          (setq claude-code-ide-session--editor-window
                (cons (current-buffer) (selected-window)))
          ;; ponytail: raw default \r; Kitty keyboard mode would need ghostel--send-encoded.
          (claude-code-ide-session-send-string
           (concat "\e_pi:editor-submit;" (claude-code-ide-session--editor-nonce)
                   "\e\\\r")))
      (when binding (call-interactively binding)))))

(defun claude-code-ide-session--editor-answer (request kind)
  "Send the KIND answer packet for the accepted REQUEST, at most once."
  (when (memq request claude-code-ide-session--editor-requests)
    (setq claude-code-ide-session--editor-requests
          (delq request claude-code-ide-session--editor-requests))
    (when (buffer-live-p (cdr request))
      (with-current-buffer (cdr request)
        (when (derived-mode-p 'ghostel-mode)
          (claude-code-ide-session-send-omp-packet
           (concat "editor-" kind) (car request)))))))

(defun claude-code-ide-session--editor-target-window (request)
  "Return the window REQUEST should open its prompt in.
That is the window that received its editor key, when that key belongs
to REQUEST's Session and the window is still alive.  Otherwise use the
Session's own window, so a slow open cannot take over a window the user
selected meanwhile."
  (let* ((session (cdr request))
         (record claude-code-ide-session--editor-window)
         (window (and (eq (car-safe record) session) (cdr record))))
    (if (window-live-p window)
        window
      (get-buffer-window session))))

(defun claude-code-ide-session--editor-visit (request buffer)
  "Show BUFFER as the prompt buffer for the accepted REQUEST.
On any error, answer `cancel', kill BUFFER, and re-signal."
  (condition-case err
      (progn
        (with-current-buffer buffer
          (with-editor-mode 1)
          (add-hook 'with-editor-post-finish-hook
                    (lambda () (claude-code-ide-session--editor-answer request "done"))
                    nil t)
          (add-hook 'with-editor-post-cancel-hook
                    (lambda () (claude-code-ide-session--editor-answer request "cancel"))
                    nil t))
        ;; Replace the buffer of the window the key was pressed in.  Killing
        ;; the prompt restores that window's previous buffer, and the Session
        ;; keeps its own window.
        (when-let* ((window (claude-code-ide-session--editor-target-window request)))
          (select-window window))
        (switch-to-buffer buffer))
    ((error quit)
     (claude-code-ide-session--editor-answer request "cancel")
     (when (buffer-live-p buffer)
       (with-current-buffer buffer
         (with-editor-mode -1)
         (remove-hook 'kill-buffer-query-functions
                      #'with-editor-kill-buffer-noop t)
         (set-buffer-modified-p nil))
       (kill-buffer buffer))
     (signal (car err) (cdr err)))))

(defun claude-code-ide-session--editor-remote-preflight (host)
  "Signal a `user-error' unless HOST can be visited over RPC now."
  (unless (or (fboundp 'claude-code-ide-remote-project-open-file)
              (and (require 'claude-code-ide-remote-project nil t)
                   (fboundp 'claude-code-ide-remote-project-open-file)))
    (user-error "Editing a remote prompt needs claude-code-ide-remote-project"))
  (unless (member host claude-code-ide-remote-hosts)
    (user-error "Host %s is not in `claude-code-ide-remote-hosts'" host))
  (unless (claude-code-ide-remote-project-target-available-p)
    (user-error "Remote file access requires Emacs 30.1 and a compatible RPC client")))

(defun claude-code-ide-session--editor-visit-or-cancel (request thunk)
  "Call THUNK to visit the buffer for REQUEST when it is still accepted.
On any error answer `cancel' once and show one message."
  (when (memq request claude-code-ide-session--editor-requests)
    (condition-case err
        (funcall thunk)
      ((error quit)
       (claude-code-ide-session--editor-answer request "cancel")
       (message "Prompt open failed: %s" (error-message-string err))))))

(defun claude-code-ide-session--editor-local-visit (request path)
  "Visit local PATH for REQUEST on a timer, off Ghostel's VT callback."
  (run-at-time
   0 nil
   #'claude-code-ide-session--editor-visit-or-cancel request
   (lambda ()
     ;; `find-file-noselect' returns whatever buffer a `find-file-hook'
     ;; left current, so look the prompt up by its file name.
     (find-file-noselect path)
     (claude-code-ide-session--editor-visit
      request (or (find-buffer-visiting path)
                  (error "No buffer visits %s" path))))))

(defun claude-code-ide-session--editor-remote-visit (request host path)
  "Visit PATH on HOST for REQUEST through the remote Project RPC transport."
  ;; ponytail: no Agent->Emacs abort during a slow open; a late buffer answers
  ;; with a stale id the Agent ignores.  Add an editor-abort OSC if this bites.
  (claude-code-ide-remote-project-open-file
   host path
   (lambda (result)
     (claude-code-ide-session--editor-visit-or-cancel
      request
      (lambda ()
        (if (eq (plist-get result :status) 'completed)
            (claude-code-ide-session--editor-visit request (plist-get result :buffer))
          (error "Remote prompt open failed: %s" (plist-get result :error))))))))

(defun claude-code-ide-session-editor-request (request-id nonce path)
  "Answer an Oh My Pi editor request from the current Session buffer.
Accept only when NONCE is this client's and REQUEST-ID is not already
accepted, so two buffers attached to one Session open one prompt.
Run every synchronous guard first, so a `user-error' sends no `ack'
and the Agent falls back to its own editor.  Then send `ack' for
REQUEST-ID and visit PATH locally or through the Session's remote host.
Both visits run later, outside Ghostel's native VT callback."
  (when (and (stringp nonce)
             (not (string-empty-p nonce))
             (equal nonce claude-code-ide-session--editor-nonce)
             (not (assoc request-id claude-code-ide-session--editor-requests)))
    (when-let* ((session (claude-code-ide--session-for-buffer)))
      (let ((host (claude-code-ide-session-host session))
            (request (cons request-id (current-buffer))))
        (when host
          (claude-code-ide-session--editor-remote-preflight host))
        (push request claude-code-ide-session--editor-requests)
        (claude-code-ide-session-send-omp-packet "editor-ack" request-id)
        (condition-case err
            (if host
                (claude-code-ide-session--editor-remote-visit request host path)
              (claude-code-ide-session--editor-local-visit request path))
          ((error quit)
           (claude-code-ide-session--editor-answer request "cancel")
           (signal (car err) (cdr err))))))))

(defun claude-code-ide-session-spawn-announce (name)
  "Attach the Sibling Session NAME that this Oh My Pi Session announced.
Ghostel calls this inside its VT parser, so only check the caller and
NAME here and schedule `claude-code-ide--adopt-spawned-session' with
the Session's host and zmx name.  The adopt step attaches NAME only
when its `cci-parent' label is that zmx name.  Terminal text cannot
set a zmx label, so a fake announcement can attach only a child that
this Session spawned.
Return nil."
  (when-let* ((session (claude-code-ide--session-for-buffer))
              ((eq (claude-code-ide-session-cli-type session) 'omp))
              (parent (claude-code-ide-session-zmx-name session))
              ((claude-code-ide-zmx--valid-name-p name)))
    (run-at-time 0 nil #'claude-code-ide--adopt-spawned-session
                 (claude-code-ide-session-host session) name nil parent))
  nil)

(with-eval-after-load 'ghostel
  (when (boundp 'ghostel-eval-cmds)
    (dolist (command '("claude-code-ide-session-editor-request"
                       "claude-code-ide-session-spawn-announce"))
      (unless (assoc command ghostel-eval-cmds)
        (push (list command (intern command)) ghostel-eval-cmds)))))

;; `<return>' reaches RET through `function-key-map', so RET alone covers both.
(let ((map (cdar claude-code-ide-session--emulation-mode-map-alist)))
  (define-key map (kbd "C-g") #'claude-code-ide-session-send-control-g-marked)
  (define-key map (kbd "RET") #'claude-code-ide-session-send-return-marked))

(defun claude-code-ide-session-setup-terminal-keybindings ()
  "Set up package-owned keybindings for the current Session buffer."
  (claude-code-ide-session--ensure-ghostel-buffer)
  (local-set-key (kbd "S-<return>") #'claude-code-ide-insert-newline)
  (local-set-key (kbd "C-<escape>") #'claude-code-ide-send-escape))

(defalias 'claude-code-ide--configure-ghostel-buffer
  #'claude-code-ide-session--configure-ghostel-buffer)
(defalias 'claude-code-ide--terminal-send-string
  #'claude-code-ide-session-send-string)
(defalias 'claude-code-ide--terminal-send-escape
  #'claude-code-ide-session-send-escape)
(defalias 'claude-code-ide--terminal-send-return
  #'claude-code-ide-session-send-return)
(defalias 'claude-code-ide--setup-terminal-keybindings
  #'claude-code-ide-session-setup-terminal-keybindings)

(defun claude-code-ide-session--install-hook-wiring ()
  "Install Ghostel Session hooks."
  (with-eval-after-load 'ghostel
    (add-hook 'ghostel-mode-hook #'claude-code-ide--maybe-enable-session-mode)))

(claude-code-ide-session--install-hook-wiring)

(require 'claude-code-ide-session-idle)

(provide 'claude-code-ide-session)

;;; claude-code-ide-session.el ends here
