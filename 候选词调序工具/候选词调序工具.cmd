@echo off
chcp 936 >nul
title 候选词调序工具
set "PS1=%~dp0工具脚本\weight_tool.ps1"

:menu
call :frame "候选词调序工具"
echo   1  开启
echo   2  关闭
echo   3  查看开启状态
echo   4  把临时权重写回词库
echo   5  还原词库
echo   6  清理备份
echo   0  退出
call :rule
set /p "ch=输入序号后回车："
if "%ch%"=="1" goto m_on
if "%ch%"=="2" goto m_off
if "%ch%"=="3" goto m_status
if "%ch%"=="4" goto m_apply
if "%ch%"=="5" goto m_restore
if "%ch%"=="6" goto m_clean
if "%ch%"=="0" exit /b
goto menu

:m_on
call :frame "1  开启"
echo   把权重功能装进用户目录的 lua 文件夹，
echo   给 rime.lua 和 wubi.custom.yaml 各加一个标记块，
echo   然后部署并重启输入法。
echo.
echo   改动前自动备份到 备份\配置备份
call :rule
call :confirm
if /i "%y%"=="y" goto do_on
goto menu

:do_on
call :frame "1  开启"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" on
echo.
pause
goto menu

:m_off
call :frame "2  关闭"
echo   删掉 rime.lua 和 wubi.custom.yaml 里的标记块，
echo   再删掉用户目录 lua 文件夹里的载荷，
echo   候选顺序回到词库原样。
echo.
echo   临时权重.txt 的数据会保留，
echo   改动前自动备份到 备份\配置备份
call :rule
call :confirm
if /i "%y%"=="y" goto do_off
goto menu

:do_off
call :frame "2  关闭"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" off
echo.
pause
goto menu

:m_status
call :frame "3  查看开启状态"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" status
echo.
pause
goto menu

:m_apply
call :frame "4  把临时权重写回词库"
echo   把 临时权重.txt 里的权重写进 wubi.dict.yaml 第三列，
echo   原词库先备份到 备份\词库备份，然后重新部署。
echo.
echo   注意：部署期间打字会停顿一下。
call :rule
call :confirm
if /i "%y%"=="y" goto do_apply
goto menu

:do_apply
call :frame "4  把临时权重写回词库"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" apply
echo.
pause
goto menu

:m_restore
call :frame "5  还原词库"
echo   用 备份\词库备份 里最近的一份 .bak 覆盖当前词库，
echo   然后重新部署。
echo.
echo   这一步会丢掉备份之后的权重改动。
call :rule
call :confirm
if /i "%y%"=="y" goto do_restore
goto menu

:do_restore
call :frame "5  还原词库"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" restore
echo.
pause
goto menu

:m_clean
call :frame "6  清理备份"
echo   1  配置备份
echo   2  词库备份
echo   3  载荷备份
echo   0  返回主菜单
echo.
echo   只删对应文件夹里的内容，三个分类文件夹保留。
call :rule
set /p "k=输入序号后回车："
if "%k%"=="1" goto c_cfg
if "%k%"=="2" goto c_dict
if "%k%"=="3" goto c_payload
if "%k%"=="0" goto menu
goto m_clean

:c_cfg
call :frame "6  清理备份 - 配置备份"
echo   删除 备份\配置备份 下的所有时间戳文件夹，
echo   也就是每次开/关前留的 rime.lua、custom.yaml
echo   和 lua 载荷。
echo.
echo   文件夹 备份\配置备份 本身保留。
call :rule
call :confirm
if /i "%y%"=="y" goto do_c_cfg
goto m_clean

:do_c_cfg
call :frame "6  清理备份 - 配置备份"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" clean -Kind 1 -Force
echo.
pause
goto m_clean

:c_dict
call :frame "6  清理备份 - 词库备份"
echo   删除 备份\词库备份 下的所有词库快照。
echo.
echo   删掉之后「还原词库」就没得还原了。
echo   文件夹 备份\词库备份 本身保留。
call :rule
call :confirm
if /i "%y%"=="y" goto do_c_dict
goto m_clean

:do_c_dict
call :frame "6  清理备份 - 词库备份"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" clean -Kind 2 -Force
echo.
pause
goto m_clean

:c_payload
call :frame "6  清理备份 - 载荷备份"
echo   删除 备份\载荷备份 下的所有历史 lua 备份。
echo.
echo   文件夹 备份\载荷备份 本身保留。
call :rule
call :confirm
if /i "%y%"=="y" goto do_c_payload
goto m_clean

:do_c_payload
call :frame "6  清理备份 - 载荷备份"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" clean -Kind 3 -Force
echo.
pause
goto m_clean

:frame
cls
echo ====================================
echo   %~1
echo ====================================
echo.
exit /b

:rule
echo ------------------------------------
exit /b

:confirm
set /p "y=输入 y 确认，直接回车返回："
exit /b
