@echo off
setlocal
cd /d "%~dp0"

where py >nul 2>nul && goto use_py
where python >nul 2>nul && goto use_python

echo Python 3.9+ was not found.
echo Install it from https://www.python.org/downloads/ and then run:
echo   python -m pip install -r "%~dp0requirements.txt"
pause
exit /b 1

:use_py
py -3 "%~dp0happ_decrypt.py" %*
exit /b %errorlevel%

:use_python
python "%~dp0happ_decrypt.py" %*
exit /b %errorlevel%